"""Validate deployment and operation against pre-existing token and feed fixtures, offline."""
import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlparse

from anvil import ROOT, ROLES, Contract, Market, command, fresh_node, source_identity

sys.path.insert(0, str(ROOT / "script" / "deploy"))
from external import TEMPLATE, create, deploy
from monitor import inspect
from sync_portfolio import prepare

OUTPUT = ROOT / "cache" / "external" / "report.json"
UNIT = 10**18
PLEDGE = 10**8


class ExternalMarket(Market):
    def __init__(self, node, home, port):
        self.node = node
        self.roles = dict(zip(ROLES, node.rpc("eth_accounts"), strict=True))
        self.report = {**source_identity(), "mode": "external", "transactions": [], "checks": {}}

        def fixture(name, *args):
            receipt = create(node, self.roles["minter"], f"test/support/{name}.sol:{name}", *args)
            self.report.setdefault("fixtureReceipts", []).append(receipt)
            return Contract(name, receipt["contractAddress"], node)

        self.usd = fixture("ExampleAsset", 18)
        self.eth = fixture("ExampleAsset", 8)
        self.collateral_feed = fixture("ExampleFeed", 8, 2000 * 10**8)
        self.debt_feed = fixture("ExampleFeed", 6, 10**6)
        profile = json.loads(TEMPLATE.read_text(encoding="utf-8"))
        profile["pair"].update(debt=self.usd.address, collateral=self.eth.address)
        profile["source"].update(collateralFeed=self.collateral_feed.address, debtFeed=self.debt_feed.address)
        manifest = deploy(port, json.loads(json.dumps(profile, sort_keys=True)), home)
        self.report["manifest"] = manifest
        self.protocol = Contract("ConfiguredVeyra", manifest["contracts"]["ConfiguredVeyra"], node)
        node.rpc("evm_setAutomine", False)


def verify(m, home, port):
    p = m.protocol
    m.claim("cross price", p.read("price"), 2000 * UNIT)
    m.claim("profile limit", p.read("maxActiveLoans"), 500)
    m.fund([("lp1", m.usd, 5000 * UNIT), ("borrower1", m.eth, PLEDGE),
            ("borrower1", m.usd, 100 * UNIT), ("liquidator", m.usd, 2000 * UNIT)])
    m.mine(m.tx("lp1", "supply", 5000 * UNIT), m.tx("borrower1", "subscribe"),
           m.tx("borrower1", "openLoanBounded", 950 * UNIT, PLEDGE, 700))
    m.claim("paid opening reserve", p.read("reserve"), 1425 * UNIT // 1000)
    m.claim("healthy monitor", inspect(home, port)["status"], "ok")
    m.mine(m.tx("admin", "publishPrice", 1), expect_success=False)
    m.mine(m.tx("oracle", "setAnswer", 2 * 10**6, contract=m.debt_feed))
    m.mine(m.tx("liquidator", "liquidate", 1), expect_success=False)
    pending = inspect(home, port)
    m.claim("pending quote hidden", pending["liquidatableIds"], None)
    m.claim("refresh alert", "oracle_refresh_required" in [a["reason"] for a in pending["alerts"]], True)
    m.node.rpc("evm_setAutomine", True)
    m.report["operator"] = prepare(home, port)
    m.claim("refresh mined", len(m.report["operator"]["transactions"]), 1)
    m.claim("refresh idempotent", prepare(home, port)["transactions"], [])
    m.node.rpc("evm_setAutomine", False)
    m.claim("debt token repriced", p.read("price"), 1000 * UNIT)
    observed = inspect(home, port)
    m.report["monitor"] = observed
    m.claim("liquidation after reprice", observed["liquidatableIds"], [1])
    m.claim("loss verified", observed["impairment"] > 0 and observed["status"] == "warning", True)
    m.mine(m.tx("oracle", "setOffline", True, contract=m.collateral_feed))
    m.claim("oracle unavailable", inspect(home, port)["status"], "critical")
    m.mine(m.tx("borrower1", "repay", 1, 5 * UNIT))
    m.mine(m.tx("payer", "refreshPrice"), expect_success=False)
    m.mine(m.tx("oracle", "setOffline", False, contract=m.collateral_feed),
           m.tx("liquidator", "liquidate", 1))
    m.claim("collateral settled", p.read("available", m.roles["liquidator"], m.eth.address), PLEDGE)
    m.claim("debt closed", p.read("activeLoanCount"), 0)
    m.claim("realized uncovered loss", p.read("uncoveredLoss") > 0, True)
    final = inspect(home, port)
    for name in ("Debt", "Collateral"):
        m.claim(name + " custody", final["reserves"][name]["difference"], 0)
    m.report["passed"] = True


def main():
    command("forge", "build")
    with fresh_node() as node, TemporaryDirectory() as temp:
        port = urlparse(node.url).port
        market = ExternalMarket(node, Path(temp), port)
        verify(market, Path(temp), port)
        OUTPUT.parent.mkdir(parents=True, exist_ok=True)
        OUTPUT.write_text(json.dumps(market.report, indent=2) + "\n", encoding="utf-8")
        print(f"External market passed. {len(market.report['checks'])} checks. {OUTPUT}")


if __name__ == "__main__":
    try:
        main()
    except subprocess.CalledProcessError as error:
        print(error.stdout[-1000:], error.stderr[-1000:], file=sys.stderr)
        raise
