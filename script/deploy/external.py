"""Deploy an isolated market against existing ERC-20s and price feeds on local Anvil."""
import argparse
import json
import re
import sys
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(SCRIPT / "verify"))
sys.path.insert(0, str(SCRIPT / "ops"))
from anvil import ROOT, Contract, Node, check, command, source_identity
from checkpoint import atomic_file, digest, json_bytes, verify_market

ZERO = "0x" + "0" * 40
TEMPLATE = Path(__file__).with_name("market.example.json")


def create(node, sender, contract, *arguments):
    result = json.loads(command(
        "forge", "create", contract, "--rpc-url", node.url, "--unlocked", "--from", sender,
        "--broadcast", "--json", "--constructor-args", *map(str, arguments),
    ))
    receipt = node.rpc("eth_getTransactionReceipt", result["transactionHash"])
    check("deployment receipt", receipt["status"], "0x1")
    check("contract address", receipt["contractAddress"].lower(), result["deployedTo"].lower())
    return receipt


def validate(node, profile):
    check("Anvil", "anvil" in node.rpc("web3_clientVersion").lower(), True)
    check("node chain", int(node.rpc("eth_chainId"), 16), 31337)
    check("profile chain", profile["chainId"], 31337)
    schema = json.loads(TEMPLATE.read_text(encoding="utf-8"))
    check("market fields", set(profile), set(schema))
    for section in ("accounts", "pair", "risk", "source"):
        check(section, set(profile[section]), set(schema[section]))
        for field, example in schema[section].items():
            value = profile[section][field]
            if isinstance(example, str):
                if not isinstance(value, str) or not re.fullmatch("0x[0-9a-fA-F]{40}", value):
                    raise ValueError(f"{field} must be a contract address")
                if not (field == "debtFeed" and value == ZERO):
                    check(field + " has code", node.rpc("eth_getCode", value, "latest") != "0x", True)
            elif type(value) is not int or value < 0:
                raise ValueError(f"{field} must be an unsigned integer")
    accounts = node.rpc("eth_accounts")
    roles = {role: accounts[index] for role, index in profile["accounts"].items()}
    check("distinct local roles", len(set(roles.values())), len(roles))
    roles.update({f"account{i}": user for i, user in enumerate(accounts) if user not in roles.values()})
    return roles


def deploy(port, profile, home):
    node = Node(f"http://127.0.0.1:{port}")
    roles = validate(node, profile)
    target = home / "instance.json"
    if target.exists():
        raise FileExistsError(target)
    home.mkdir(parents=True, exist_ok=True)

    artifact = json.loads((ROOT / "out/ConfiguredVeyra.sol/ConfiguredVeyra.json").read_text(encoding="utf-8"))
    inputs = next(entry["inputs"] for entry in artifact["abi"] if entry["type"] == "constructor")

    def struct(section):
        # Encode tuples in ABI order, independent of JSON object key order.
        components = next(field["components"] for field in inputs if field["name"] == section)
        values = dict(profile[section])
        if section == "source":
            values["chainId"] = profile["chainId"]
        check(section + " ABI", set(values), {field["name"] for field in components})
        return "(" + ",".join(str(values[field["name"]]) for field in components) + ")"

    receipt = create(node, roles["deployer"], "src/core/ConfiguredVeyra.sol:ConfiguredVeyra",
                     struct("pair"), roles["admin"], roles["guardian"], roles["treasury"],
                     struct("risk"), struct("source"))
    market = Contract("ConfiguredVeyra", receipt["contractAddress"], node)
    oracle = "0x" + format(market.read("oracle"), "040x")
    pair, feeds = profile["pair"], profile["source"]
    contracts = {"ConfiguredVeyra": market.address, "ChainlinkOracle": oracle, "Debt": pair["debt"],
                 "Collateral": pair["collateral"], "CollateralFeed": feeds["collateralFeed"]}
    contracts["RiskEngine"] = "0x" + format(market.read("riskEngine"), "040x")
    if feeds["debtFeed"] != ZERO:
        contracts["DebtFeed"] = feeds["debtFeed"]
    identity = {
        **source_identity(), "chainId": 31337, "mode": "external", "profile": profile, "roles": roles,
        "contracts": contracts, "deploymentBlock": int(receipt["blockNumber"], 16),
        "deploymentBlockHash": receipt["blockHash"], "deploymentTransactions": [receipt["transactionHash"]],
        "runtimeSha256": {name: digest(bytes.fromhex(node.rpc("eth_getCode", address, "latest")[2:]))
                          for name, address in contracts.items()},
    }
    verify_market(node, identity)
    verify_profile(node, identity)
    atomic_file(target, lambda file: file.write(json_bytes(identity)), replace=False)
    return identity


def verify_profile(node, manifest):
    profile, contracts = manifest["profile"], manifest["contracts"]
    market = Contract("ConfiguredVeyra", contracts["ConfiguredVeyra"], node)
    adapter = Contract("ChainlinkOracle", contracts["ChainlinkOracle"], node)
    check("adapter", market.read("oracle"), int(adapter.address, 16))
    for key in ("debtDecimals", "collateralDecimals"):
        check(key, market.read(key), profile["pair"][key])
    for key, getter in (("debt", "usd"), ("collateral", "eth")):
        check(key, market.read(getter), int(profile["pair"][key], 16))
    for key, val in {**profile["source"], "chainId": 31337, "maxAge": profile["risk"]["maxAge"]}.items():
        check(key, adapter.read(key), int(val, 16) if isinstance(val, str) else val)
    risk = profile["risk"]
    check("risk", market.read("riskParameters"), tuple(risk[k] for k in (
        "loanCap", "marketCap", "utilizationCap", "kink", "baseRate", "maxRate", "reserveBps")))
    check("maxActive", market.read("maxActiveLoans"), risk["maxActive"])
    check("terms", market.read("parameters"), (10 ** (profile["pair"]["debtDecimals"] + 1),
          30 * 86400, risk["maxAge"], risk["maxLtv"], risk["liquidationLtv"], risk["bonus"]))
    for role in ("admin", "guardian", "treasury"):
        check(role, market.read(role), int(manifest["roles"][role], 16))
    return market, adapter


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", required=True, type=Path)
    parser.add_argument("--profile", required=True, type=Path)
    parser.add_argument("--port", type=int, default=8545)
    args = parser.parse_args()
    command("forge", "build")
    manifest = deploy(args.port, json.loads(args.profile.read_text(encoding="utf-8-sig")), args.home)
    print(json.dumps(manifest["contracts"], indent=2))
