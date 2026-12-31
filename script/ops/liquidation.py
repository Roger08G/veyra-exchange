"""Preview one liquidation, or execute it with explicit limits on a verified local Anvil."""
import argparse
import json
import time
from pathlib import Path

from monitor import inspect
from anvil import Contract, Node, check
from checkpoint import verify_market


def run(home, port, loan_id, *, actor=None, max_repayment=None, min_seized=None, deadline=None, execute=False):
    observation = inspect(home, port)
    risk = observation["risk"]
    if observation["status"] == "critical" or risk["positions"] is None:
        raise ValueError("Check monitor alerts and refresh the price before quoting")
    quote = risk["positions"].get(str(loan_id))
    if quote is None:
        raise ValueError("No such active loan")
    result = {"block": observation["block"], "timestamp": observation["timestamp"], "loanId": loan_id,
              "liquidationsPaused": risk["liquidationsPaused"], "quote": quote, "transaction": None}
    if not execute:
        return result

    if risk["liquidationsPaused"] or quote["repaid"] == 0:
        raise ValueError("Liquidation paused or position healthy")
    limits = (max_repayment, min_seized, deadline)
    if not actor or not all(type(value) is int and 0 < value < 2**256 for value in limits):
        raise ValueError("Execution needs an actor, maximum repayment, minimum award and Unix deadline")
    if max_repayment < quote["repaid"] or min_seized > quote["seized"] or deadline < observation["timestamp"]:
        raise ValueError("Quote outside execution limits")
    manifest = json.loads((home / "instance.json").read_text(encoding="utf-8"))
    node = Node(f"http://127.0.0.1:{port}")
    check("Anvil", "anvil" in node.rpc("web3_clientVersion").lower(), True)
    check("local chain", manifest["chainId"], 31337)
    verify_market(node, manifest)
    name = "ConfiguredVeyra" if manifest.get("mode") == "external" else "Veyra"
    market = Contract(name, manifest["contracts"][name], node)
    sender = manifest["roles"][actor]
    data = market.data("liquidateBounded", (loan_id, *limits))
    tx = {"from": sender, "to": market.address, "data": data, "gas": hex(2_000_000)}
    node.rpc("eth_call", tx, "pending")
    tx_hash = node.rpc("eth_sendTransaction", tx)
    timeout = time.monotonic() + 15
    while time.monotonic() < timeout:
        receipt = node.rpc("eth_getTransactionReceipt", tx_hash)
        if receipt:
            check(f"liquidation receipt {tx_hash}", receipt["status"], "0x1")
            result["transaction"] = receipt
            return result
        time.sleep(0.1)
    raise TimeoutError(f"Check receipt before retrying: {tx_hash}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", required=True, type=Path)
    parser.add_argument("--port", type=int, default=8545)
    parser.add_argument("--loan-id", type=int, required=True)
    parser.add_argument("--actor")
    parser.add_argument("--max-repayment", type=int)
    parser.add_argument("--min-seized", type=int)
    parser.add_argument("--deadline", type=int)
    parser.add_argument("--execute", action="store_true")
    print(json.dumps(run(**vars(parser.parse_args())), indent=2))
