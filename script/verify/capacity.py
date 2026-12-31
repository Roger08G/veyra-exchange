"""Verify admission, exits and the transaction gas limit with a full market on local Anvil."""

import json
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory
from urllib.parse import urlparse

from acceptance import DAY, ETH, USD, verify_deployment
from anvil import ROOT, ROLES, Market, check, command, fresh_node, source_identity

sys.path.insert(0, str(ROOT / "script" / "ops"))
CAP = 1000
OUTPUT = ROOT / "cache" / "capacity" / "report.json"


def sync(m, next_window=False):
    p = m.protocol
    _, progress, required, done = p.read("portfolioStatus", next_window)
    gas = []
    while not done:
        m.mine(m.tx("payer", "syncPortfolio", next_window, 64))
        _, count, total, done = p.read("portfolioStatus", next_window)
        check("batch progress", (count, total), (min(progress + 64, required), required))
        progress = count
        gas.append(int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16))
    check("batch count", len(gas), (required + 63) // 64)
    check("batch gas", max(gas) <= 4_000_000, True)
    check("total gas for 1000 positions", sum(gas) < 35_000_000, True)
    m.report.setdefault("refreshGas", []).append({"pages": len(gas), "total": sum(gas), "max": max(gas)})


def verify_operator(m):
    # Reuse the production simulation monitor and permissionless keeper on this disposable node.
    from instance import descriptor
    from monitor import inspect
    from sync_portfolio import prepare

    port = urlparse(m.node.url).port
    with TemporaryDirectory() as temp:
        home = Path(temp)
        identity = descriptor(m.node, m.report)
        (home / "instance.json").write_text(json.dumps(identity), encoding="utf-8")
        pending = inspect(home, port)
        m.claim("pending valuation is observable", pending["equity"], None)
        m.claim("pending pages", pending["portfolio"]["pages"], 16)
        m.claim("pending alarm", "portfolio_sync_required" in [a["reason"] for a in pending["alerts"]], True)
        m.node.rpc("evm_setAutomine", True)
        result = prepare(home, port)
        m.report["operator"] = result
        observed = inspect(home, port)
        m.report["monitor"] = observed
        m.claim("keeper reconciled", observed["portfolio"]["ready"], True)
        m.claim("keeper precomputed next minute", bool(observed["portfolio"]["next"][3]), True)
        m.claim("all positions repriced", len(observed["liquidatableIds"]), CAP)
        m.claim("all risk projections", len(observed["risk"]["positions"]), CAP)
        m.claim("stress at capacity", observed["risk"]["stress"][-1]["eligible"], CAP)
        m.claim("independent reconciliation", observed["equity"], observed["portfolio"]["reconstructedEquity"])
        m.claim("no critical discrepancies", observed["status"], "warning")
        m.claim("keeper idempotent", prepare(home, port)["transactions"], [])


def verify_capacity(m):
    p, usd, eth = m.protocol, m.usd, m.eth
    check("market capacity", p.read("maxActiveLoans"), CAP)
    participants = [f"candidate{i}" for i in range(CAP + 1)]
    accounts = m.node.rpc("eth_accounts")[len(ROLES):]
    m.roles.update(zip(participants, accounts, strict=True))
    m.fund([("lp1", usd, 20_100 * USD)])
    for offset in range(0, CAP + 1, 10):
        m.fund([(actor, eth, ETH) for actor in participants[offset:offset+10]])
    start = (m.node.timestamp() // 60 + 1) * 60
    m.mine(m.tx("lp1", "supply", 20_000 * USD), m.tx("oracle", "publishPrice", 2000 * USD), timestamp=start)
    opened_at = []
    for offset in range(0, CAP, 25):
        batch = participants[offset:offset+25]
        opened = m.mine(*(m.tx(actor, "openLoan", 10 * USD, ETH) for actor in batch))
        opened_at.extend([opened] * len(batch))
    applicant = participants[-1]
    m.mine(m.tx(applicant, "openLoan", 10 * USD, ETH), expect_success=False)
    m.claim("active positions after rejected opening", p.read("activeLoanCount"), CAP)
    m.claim("first active ID at capacity", p.read("activeLoanIdAt", 0), 1)
    m.claim("last active ID at capacity", p.read("activeLoanIdAt", CAP - 1), CAP)
    m.claim("applicant retains collateral", p.read("available", m.roles[applicant], eth.address), ETH)
    m.claim("opening revenue", p.read("retained", usd.address), CAP * 80_000)
    m.claim("segregated reserve", p.read("reserve"), CAP * 20_000)
    m.claim("aggregate principal and weight", p.read("portfolioTotals"), (CAP * 10 * USD, CAP * 10 * USD * 800))
    m.mine(m.tx("oracle", "publishPrice", 2000 * USD), timestamp=start + 365 * DAY + 60)
    m.mine(m.tx("lp1", "supply", 100 * USD), expect_success=False)
    sync(m)
    expected = sum(10 * USD + 10 * USD * 800 * (m.node.timestamp() - t) // (10_000 * 365 * DAY) for t in opened_at)
    m.claim("per-loan rounding after one year", p.read("riskSnapshot"), (10_000 * USD, expected, 0, 0, 10_000 * USD + expected))
    gas = m.report["gasAtCapacity"] = {}
    for method in ("supply", "redeem"):
        m.mine(m.tx("lp1", method, 100 * USD))
        gas[method] = int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16)
        m.claim(f"{method} within 150k transaction gas", gas[method] <= 150_000, True)

    sync(m, True)
    m.mine(timestamp=start + 365 * DAY + 120)
    m.claim("rollover without repricing", p.read("portfolioStatus", False)[1:], (CAP, CAP, 1))
    m.mine(m.tx("guardian", "pauseOpenings"), timestamp=m.node.timestamp() + 3660)
    first = participants[0]
    m.fund([(first, usd, 2 * USD)])
    m.mine(m.tx(first, "repayAll", 1))
    m.claim("slot released with stale price and paused openings", p.read("activeLoanCount"), CAP - 1)
    m.claim("index of closed position now points to last active loan", p.read("activeLoanIdAt", 0), CAP)
    m.mine(m.tx("oracle", "publishPrice", 2000 * USD))
    sync(m)
    m.mine(m.tx(applicant, "openLoan", 10 * USD, ETH), expect_success=False)
    m.mine(m.tx("admin", "resumeOpenings"), m.tx(applicant, "openLoan", 10 * USD, ETH))
    gas["openLast"] = int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16)
    m.claim("last opening within 650k gas", gas["openLast"] <= 650_000, True)
    m.claim("admission resumed at capacity", p.read("activeLoanCount"), CAP)
    m.claim("new position preserves ID history", p.read("activeLoan", m.roles[applicant]), CAP + 1)
    m.claim("new active ID occupies the last index", p.read("activeLoanIdAt", CAP - 1), CAP + 1)

    requested = 11_000 * USD
    m.mine(m.tx("lp1", "requestRedemption", requested))
    gas["requestRedemption"] = int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16)
    m.mine(m.tx("payer", "processRedemption"), expect_success=False)
    m.claim("insufficient cash keeps the full request", p.read("redemptionQueue")[2], requested)
    m.fund([("lp2", usd, 4000 * USD)])
    m.mine(m.tx("lp2", "supply", 4000 * USD))
    before = p.read("sharesOf", m.roles["lp1"])
    m.mine(m.tx("payer", "processRedemption"))
    gas["processRedemption"] = int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16)
    m.claim("queue operations within gas budget", max(gas["requestRedemption"], gas["processRedemption"]) <= 230_000, True)
    m.claim("only requested shares burned", p.read("sharesOf", m.roles["lp1"]), before - requested)
    m.claim("liquidity restored and queue cleared", p.read("redemptionQueue"), (0, 0, 0))
    m.claim("all positions remain active after processing", p.read("activeLoanCount"), CAP)
    m.mine(m.tx("oracle", "publishPrice", 6_300_000))
    verify_operator(m)


def main():
    report = {
        **source_identity(),
        "forge": command("forge", "--version").splitlines()[0],
        "anvil": command("anvil", "--version").splitlines()[0],
        "transactions": [], "checks": {}, "passed": False,
    }
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    try:
        with fresh_node(extra_accounts=CAP + 1) as node:
            market = Market(node, report)
            verify_deployment(market)
            verify_capacity(market)
        report["passed"] = True
        print(f"Capacity passed at {CAP} active loans. Transaction gas: {report['gasAtCapacity']}.")
        print(f"Receipts and configuration: {OUTPUT}")
    except subprocess.CalledProcessError as exc:
        report["error"] = (exc.stderr or exc.stdout or str(exc)).strip()
        raise RuntimeError(report["error"]) from exc
    except Exception as exc:
        report["error"] = str(exc)
        raise
    finally:
        OUTPUT.write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")


if __name__ == "__main__":
    main()
