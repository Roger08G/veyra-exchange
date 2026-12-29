"""Run a liquidity shortfall, repricing, reserve settlement and FIFO exit on fresh Anvil."""

import json

from acceptance import USD, ETH, verify_deployment
from anvil import ROOT, Market, command, fresh_node, source_identity

OUTPUT = ROOT / "cache" / "solvency" / "report.json"


def scenario(m):
    p, usd, eth, roles = m.protocol, m.usd, m.eth, m.roles
    m.fund([("lp1", usd, 150 * USD), ("lp2", usd, 50 * USD), ("borrower1", eth, ETH),
            ("payer", usd, 10 * USD), ("liquidator", usd, 50 * USD), ("borrower2", eth, ETH)])
    m.mine(m.tx("lp1", "supply", 150 * USD), m.tx("lp2", "supply", 50 * USD))
    m.claim("quote", p.read("quoteRate", 100 * USD), 800)
    m.mine(m.tx("borrower1", "openLoanBounded", 100 * USD, ETH, 799), expect_success=False)
    m.mine(m.tx("borrower1", "openLoanBounded", 100 * USD, ETH, 800))
    m.claim("opening reserve", p.read("reserve"), 200_000)
    m.claim("opening revenue", p.read("retained", usd.address), 800_000)
    m.mine(m.tx("lp1", "requestRedemption", 150 * USD), m.tx("lp2", "requestRedemption", 50 * USD))
    m.mine(m.tx("payer", "processRedemption"), m.tx("lp2", "redeem", 1),
           m.tx("borrower2", "openLoan", 10 * USD, ETH), expect_success=False)
    m.claim("unchanged queue", p.read("redemptionQueue"),
            (int(roles["lp1"], 16), int(roles["lp2"], 16), 200 * USD))
    m.mine(m.tx("oracle", "publishPrice", 52_500_000))
    m.claim("marked equity", p.read("equity"), 150_200_000)
    m.mine(m.tx("liquidator", "liquidate", 1))
    # One second per block. Four elapsed seconds add exactly one micro-USD of interest.
    m.claim("realized shortfall", p.read("uncoveredLoss"), 49_800_001)
    m.claim("settled equity", p.read("equity"), 150_200_000)
    m.claim("spent reserve", p.read("reserve"), 0)
    m.mine(m.tx("payer", "recapitalize", 10 * USD))
    m.claim("cash after contribution", p.read("cash"), 160_200_000)
    m.claim("unchanged shares", p.read("totalShares"), 200 * USD)
    m.mine(m.tx("recipient", "processRedemption"))
    m.claim("first redemption", p.read("available", roles["lp1"], usd.address), 120_150_000)
    m.claim("pending shares", p.read("redemptionQueue")[2], 50 * USD)
    m.mine(m.tx("recipient", "processRedemption"))
    m.claim("second redemption", p.read("available", roles["lp2"], usd.address), 40_050_000)
    m.claim("final queue", p.read("redemptionQueue"), (0, 0, 0))
    for name in ("totalShares", "cash", "equity", "uncoveredLoss", "activeLoanCount"):
        m.claim(f"final {name}", p.read(name), 0)
    m.claim("USD custody", usd.read("balanceOf", p.address),
            p.read("totalAvailable", usd.address) + p.read("retained", usd.address))
    m.claim("ETH custody", eth.read("balanceOf", p.address), p.read("totalAvailable", eth.address))


def main():
    report = {name: command(name, "--version").splitlines()[0] for name in ("forge", "cast", "anvil")}
    report.update(source_identity(), transactions=[], checks={}, passed=False)
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    try:
        with fresh_node() as node:
            market = Market(node, report)
            verify_deployment(market)
            scenario(market)
        report["passed"] = True
        print(f"Solvency passed: {len(report['transactions'])} transactions, {len(report['checks'])} checks. {OUTPUT}")
    except Exception as exc:
        report["error"] = str(exc)
        raise
    finally:
        OUTPUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
