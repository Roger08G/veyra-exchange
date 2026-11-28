"""Verify admission, exits and the transaction gas limit with a full market on local Anvil."""

import json
import subprocess

from acceptance import DAY, ETH, USD, verify_deployment
from anvil import ROOT, ROLES, Market, check, command, fresh_node, source_identity

CAP = 100
OUTPUT = ROOT / "cache" / "capacity" / "report.json"


def verify_capacity(m):
    p, usd, eth = m.protocol, m.usd, m.eth
    check("market capacity", p.read("maxActiveLoans"), CAP)
    participants = [f"candidate{i}" for i in range(CAP + 1)]
    accounts = m.node.rpc("eth_accounts")[len(ROLES):]
    m.roles.update(zip(participants, accounts, strict=True))
    m.fund([("lp1", usd, 2100 * USD)])
    m.mine(m.tx("lp1", "supply", 2000 * USD))

    # Each transaction is signed by one of this Anvil instance's unlocked accounts.
    for offset in range(0, CAP, 10):
        batch = participants[offset:min(offset + 10, CAP)]
        m.fund([(actor, eth, ETH) for actor in batch])
        m.mine(*(m.tx(actor, "openLoan", 10 * USD, ETH) for actor in batch))
    applicant = participants[-1]
    m.fund([(applicant, eth, ETH)])
    m.mine(m.tx(applicant, "openLoan", 10 * USD, ETH), expect_success=False)
    m.claim("active positions after rejected opening", p.read("activeLoanCount"), CAP)
    m.claim("first active ID at capacity", p.read("activeLoanIdAt", 0), 1)
    m.claim("last active ID at capacity", p.read("activeLoanIdAt", CAP - 1), CAP)
    m.claim("applicant retains collateral", p.read("available", m.roles[applicant], eth.address), ETH)
    m.claim("fees cover 100 openings", p.read("retained", usd.address), CAP * USD // 10)

    m.mine(timestamp=m.node.timestamp() + 365 * DAY)
    for method in ("supply", "redeem"):
        m.mine(m.tx("lp1", method, 100 * USD))
        used = int(m.report["transactions"][-1]["receipt"]["gasUsed"], 16)
        m.report.setdefault("gasAtCapacity", {})[method] = used
        m.claim(f"{method} within 2M transaction gas", used <= 2_000_000, True)

    m.mine(m.tx("guardian", "pauseOpenings"))
    first = participants[0]
    m.fund([(first, usd, 2 * USD)])
    m.mine(m.tx(first, "repayAll", 1))
    m.claim("slot released with stale price and paused openings", p.read("activeLoanCount"), CAP - 1)
    m.claim("index of closed position now points to last active loan", p.read("activeLoanIdAt", 0), CAP)
    m.mine(m.tx("oracle", "publishPrice", 2000 * USD))
    m.mine(m.tx(applicant, "openLoan", 10 * USD, ETH), expect_success=False)
    m.mine(m.tx("admin", "resumeOpenings"), m.tx(applicant, "openLoan", 10 * USD, ETH))
    m.claim("admission resumed at capacity", p.read("activeLoanCount"), CAP)
    m.claim("new position preserves ID history", p.read("activeLoan", m.roles[applicant]), CAP + 1)
    m.claim("new active ID occupies the last index", p.read("activeLoanIdAt", CAP - 1), CAP + 1)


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
