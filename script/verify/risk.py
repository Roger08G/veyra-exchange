"""Exercise EC-05 and EC-07 on a fresh market, including the bounded liquidation operator."""
import json
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlparse

from acceptance import ETH, USD, verify_deployment
from anvil import ROOT, Market, command, fresh_node, source_identity

sys.path.insert(0, str(ROOT / "script" / "ops"))
from instance import descriptor
from liquidation import run
from monitor import inspect

OUTPUT = ROOT / "cache" / "risk" / "report.json"


def verify(m, home, port):
    p, usd, eth = m.protocol, m.usd, m.eth
    (home / "instance.json").write_text(json.dumps(descriptor(m.node, m.report)), encoding="utf-8")
    m.fund([("lp1", usd, 100 * USD), ("borrower1", eth, 2 * ETH), ("borrower1", usd, 50 * USD),
            ("liquidator", usd, 50 * USD)])
    m.mine(m.tx("lp1", "supply", 100 * USD), m.tx("oracle", "publishPrice", 30 * USD),
           m.tx("borrower1", "openLoan", 16 * USD, ETH))
    m.mine(m.tx("oracle", "publishPrice", 22 * USD))
    warning = inspect(home, port)
    m.report["warning"] = warning
    m.claim("near threshold", warning["risk"]["nearLiquidationIds"], [1])
    m.claim("stress before loss", warning["risk"]["stress"][0]["eligible"], 1)
    m.claim("stress after reserve", warning["risk"]["stress"][-1]["uncovered"] > 0, True)
    m.mine(m.tx("oracle", "publishPrice", 20 * USD), m.tx("guardian", "setLiquidationsPaused", True))
    m.mine(m.tx("liquidator", "liquidate", 1), expect_success=False)
    m.mine(m.tx("guardian", "setLiquidationsPaused", False), expect_success=False)
    m.mine(m.tx("borrower1", "addCollateral", 1, ETH))
    m.claim("rescue during pause", inspect(home, port)["liquidatableIds"], [])
    m.mine(m.tx("borrower1", "removeCollateral", 1, ETH), expect_success=False)
    m.mine(m.tx("admin", "setLiquidationsPaused", False), m.tx("oracle", "publishPrice", 30 * USD))
    m.mine(m.tx("borrower1", "removeCollateral", 1, ETH), m.tx("oracle", "publishPrice", 20 * USD))
    preview = run(home, port, 1)
    m.claim("preview only", preview["transaction"], None)
    m.claim("half", preview["quote"]["repaid"], 8 * USD)
    m.claim("award", preview["quote"]["seized"], 42 * ETH // 100)
    deadline = preview["timestamp"] + 120
    m.mine(m.tx("liquidator", "liquidateBounded", 1, 8 * USD - 1, 1, deadline), expect_success=False)
    m.claim("limits rolled back", p.read("totalCollateral"), ETH)
    m.node.rpc("evm_setAutomine", True)
    # Keep the bounded operator in the same one-second cadence even on a slow CI runner.
    m.node.rpc("evm_setNextBlockTimestamp", m.node.timestamp() + 1)
    result = run(home, port, 1, actor="liquidator", max_repayment=8 * USD, min_seized=42 * ETH // 100,
                 deadline=deadline, execute=True)
    m.node.rpc("evm_setAutomine", False)
    m.report["partial"] = result
    m.claim("operator receipt", result["transaction"]["status"], "0x1")
    m.claim("same active ID", p.read("activeLoan", m.roles["borrower1"]), 1)
    m.claim("remaining collateral", p.read("totalCollateral"), 58 * ETH // 100)
    m.claim("preserved equity", p.read("equity"), 100 * USD)
    m.claim("cured", inspect(home, port)["liquidatableIds"], [])
    m.mine(m.tx("liquidator", "liquidate", 1), expect_success=False)
    m.mine(m.tx("oracle", "publishPrice", 10_500_000))
    before = inspect(home, port)
    m.report["secondShock"] = before
    m.claim("full settlement required", before["risk"]["positions"]["1"]["remainingDebt"], 0)
    m.mine(m.tx("liquidator", "liquidate", 1))
    m.claim("closed", p.read("activeLoanCount"), 0)
    m.claim("reserve consumed", p.read("reserve"), 0)
    m.claim("loss after coverage", p.read("uncoveredLoss"), 2_168_000)
    m.claim("no double charge", p.read("equity"), before["equity"])
    m.mine(m.tx("oracle", "publishPrice", 30 * USD), m.tx("borrower1", "openLoan", 8 * USD, ETH // 2))
    m.mine(m.tx("borrower1", "addCollateral", 2, ETH // 4), timestamp=m.node.timestamp() + 3601)
    stale = inspect(home, port)
    m.claim("stale suppresses projections", stale["risk"]["positions"], None)
    m.claim("stale suppresses stress", stale["risk"]["stress"], None)
    m.mine(m.tx("borrower1", "removeCollateral", 2, 1), expect_success=False)
    m.mine(m.tx("borrower1", "repayAll", 2))
    final = inspect(home, port)
    for name in ("MockUSD", "MockETH"):
        m.claim(name + " custody", final["reserves"][name]["difference"], 0)
    m.claim("all collateral released", p.read("totalCollateral"), 0)


if __name__ == "__main__":
    command("forge", "build")
    report = {**source_identity(), "transactions": [], "checks": {}}
    with fresh_node() as node, TemporaryDirectory() as temp:
        market = Market(node, report)
        verify_deployment(market)
        verify(market, Path(temp), urlparse(node.url).port)
    report["passed"] = True
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")
    print(f"Risk passed. {len(report['checks'])} checks. {OUTPUT}")
