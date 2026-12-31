"""Read-only monitor of a private Veyra instance. All contract reads use the same block."""
import argparse
import json
from http.client import HTTPException
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "verify"))
from anvil import Contract, Node, check
from checkpoint import verify_market
from risk_report import assess, scenarios
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "deploy"))
from external import verify_profile


class Snapshot(Node):
    def __init__(self, port):
        super().__init__(f"http://127.0.0.1:{port}")
        self.head = self.rpc("eth_getBlockByNumber", "latest", False)

    def rpc(self, method, *params):
        if method == "eth_call":
            params = (*params[:-1], self.head["number"])
        return super().rpc(method, *params)


def inspect(home, port):
    manifest = json.loads((home / "instance.json").read_text(encoding="utf-8"))
    node = Snapshot(port)
    check("manifest chain", manifest["chainId"], 31337)
    verify_market(node, manifest)
    external = manifest.get("mode") == "external"
    if external:
        market, adapter = verify_profile(node, manifest)
        tokens = ("Debt", "Collateral")
        contracts = {name: Contract("IERC20", manifest["contracts"][name], node) for name in tokens}
    else:
        tokens = ("MockUSD", "MockETH")
        contracts = {name: Contract(name, manifest["contracts"][name], node) for name in (*tokens, "Veyra")}
        market = contracts["Veyra"]
        for role in ("admin", "oracle", "guardian", "treasury"):
            check(role, market.read(role), int(manifest["roles"][role], 16))
    engine = Contract("RiskEngine", manifest["contracts"]["RiskEngine"], node)
    check("risk engine address", market.read("riskEngine"), int(engine.address, 16))
    check("risk engine market", engine.read("market"), int(market.address, 16))
    alerts = []

    def alert(level, reason):
        alerts.append({"level": level, "reason": reason})

    now = int(node.head["timestamp"], 16)
    publication = market.read("priceUpdatedAt")
    age = now - publication
    pending = node.rpc("eth_getBlockByNumber", "pending", False)
    next_age = int(pending["timestamp"], 16) - publication
    _, _, ttl, max_ltv, liquidation_ltv, bonus = market.read("parameters")
    debt_unit = 10 ** market.read("debtDecimals")
    paused = bool(market.read("liquidationsPaused"))
    if paused:
        alert("warning", "liquidations_paused")
    collateral_unit = 10 ** market.read("collateralDecimals") if external else 10**18
    bonus_scale = collateral_unit * (10_000 + bonus) // 10_000
    price = market.read("price")
    fresh = bool(price) and 0 <= age <= ttl
    if external:
        try:
            observation = adapter.read("read")
        except (RuntimeError, ValueError):
            fresh = False
            alert("critical", "oracle_read_failed")
        else:
            if observation != (price, publication):
                fresh = False
                alert("warning", "oracle_refresh_required")
    if not fresh:
        alert("warning", "price_unavailable")
    elif next_age > ttl:
        alert("warning", "price_expires_before_next_block")
    elif max(age, next_age) >= ttl * 9 // 10:
        alert("warning", "price_near_expiry")
    count, cap = market.read("activeLoanCount"), market.read("maxActiveLoans")
    if count > cap:
        alert("critical", "loan_count_exceeds_cap")
    elif count * 10 >= cap * 9:
        alert("warning", "loan_capacity")
    locked = market.read("totalCollateral")
    cash = market.read("cash")
    window, batch, direct = market.read("portfolioParameters")
    check("portfolio parameters", (window, batch, direct), (60, 64, 8))
    current = market.read("portfolioStatus", False)
    following = market.read("portfolioStatus", True)
    ready = bool(current[3]) or count <= direct
    for index, (start, done, needed, complete) in enumerate((current, following)):
        if (start != now - now % window + index * window or done > needed
                or needed != count or bool(complete) != (done == needed)):
            alert("critical", "invalid_portfolio_progress")
    if not ready:
        alert("warning", "portfolio_sync_required")
    elif count > direct and not following[3] and now % window >= window // 2:
        alert("warning", "next_portfolio_pending")
    equity = market.read("equity") if ready else None
    if not external and cap != 1000:
        alert("critical", "unexpected_loan_cap")
    outstanding, collateral, drawn, impairment = 0, 0, 0, 0
    reserve = market.read("reserve")
    losses = market.read("uncoveredLoss")
    _, _, queued = market.read("redemptionQueue")
    if queued:
        alert("warning", "redemptions_pending")
    if losses:
        alert("warning", "unreplenished_loss")
    seen = set()
    eligible = [] if fresh else None
    assessments = {} if fresh else None
    near = [] if fresh else None
    sampled = set()
    weight = 0
    positions = []
    for offset in range(0, min(count, 1000), batch):
        page = market.portfolio_page(offset, batch)
        check("portfolio page length", len(page), min(batch, count-offset))
        positions.extend(page)
    for loan_id, status, principal, interest, debt, pledge, rate in positions:
        weight += principal * rate
        if status != 1 or loan_id in seen or debt != principal + interest:
            alert("critical", f"position_inconsistent_{loan_id}")
        seen.add(loan_id)
        outstanding += debt
        drawn += principal
        recoverable = (pledge * price + bonus_scale - 1) // bonus_scale
        impairment += max(0, debt - recoverable)
        collateral += pledge
        if fresh:
            result = assess(debt, pledge, price, debt_unit, collateral_unit, max_ltv, liquidation_ltv, bonus_scale)
            assessments[str(loan_id)] = result
            if result["repaid"]:
                eligible.append(loan_id)
                state = "partial" if result["remainingDebt"] else "full"
            else:
                state = "healthy"
                if result["healthBps"] < 11_000:
                    near.append(loan_id)
            # Cross-check one example per decision without adding one RPC round trip per position.
            if state not in sampled:
                check("risk assessment", engine.read("preview", loan_id), tuple(result.values()))
                sampled.add(state)
    if near:
        alert("warning", "near_liquidation")
    if eligible:
        alert("warning", "liquidatable_positions")
    covered = min(impairment, reserve)
    if impairment and fresh:
        alert("warning", "impaired_portfolio")
    expected = (drawn, outstanding, impairment, covered, cash + outstanding - impairment + covered)
    if market.read("portfolioTotals") != (drawn, weight) or collateral != locked:
        alert("critical", "portfolio_totals_mismatch")
    if ready and (market.read("riskSnapshot") != expected or equity != expected[-1]):
        alert("critical", "position_totals_mismatch")
    if market.read("openingsPaused"):
        alert("warning", "openings_paused")
    if equity is not None and equity < cash:
        alert("critical", "equity_below_cash")
    elif equity and cash == 0:
        alert("warning", "pool_cash_exhausted")
    reserves = {}
    for name, getter, pool in ((tokens[0], "usd", cash), (tokens[1], "eth", locked)):
        token = contracts[name]
        check(getter, market.read(getter), int(token.address, 16))
        if external:
            precision = market.read("debtDecimals" if getter == "usd" else "collateralDecimals")
        else:
            check(name + " minter", token.read("minter"), int(manifest["roles"]["minter"], 16))
            precision = 6 if getter == "usd" else 18
        check(name + " decimals", token.read("decimals"), precision)
        if not market.read("enabled", token.address):
            alert("warning", name + "_disabled")
        available = market.read("totalAvailable", token.address)
        retained = market.read("retained", token.address)
        held = token.read("balanceOf", market.address)
        protection = reserve if getter == "usd" else 0
        difference = held - (available + retained + pool + protection)
        reserves[name] = {"custody": held, "available": available, "retained": retained,
                          "poolOrCollateral": pool, "lossReserve": protection, "difference": difference}
        if difference < 0:
            alert("critical", name + "_custody_deficit")
        elif difference > 0:
            alert("warning", name + "_unassigned_surplus")
    check("snapshot block hash", node.rpc("eth_getBlockByNumber", node.head["number"], False)["hash"], node.head["hash"])
    stress = scenarios(positions, price, collateral_unit, liquidation_ltv, bonus_scale, reserve) if fresh else None
    status = "warning" if alerts else "ok"
    if any(a["level"] == "critical" for a in alerts):
        status = "critical"
    return {"status": status, "block": int(node.head["number"], 16), "blockHash": node.head["hash"],
            "timestamp": now, "priceAgeSeconds": age, "pendingPriceAgeSeconds": next_age, "activeLoans": count, "loanCap": cap,
            "principal": drawn, "annualWeight": weight, "impairment": impairment, "covered": covered,
            "portfolio": {"ready": ready, "current": current, "next": following,
                          "reconstructedEquity": expected[-1], "pages": (count + batch - 1) // batch},
            "uncoveredLoss": losses, "queuedShares": queued,
            "risk": {"liquidationsPaused": paused, "nearLiquidationIds": near, "positions": assessments,
                     "stress": stress, "checkedDecisions": sorted(sampled)},
            "liquidatableIds": eligible, "outstandingDebt": outstanding, "cash": cash, "equity": equity, "reserves": reserves, "alerts": alerts}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--home", type=Path, required=True)
    parser.add_argument("--port", type=int, default=8545)
    parser.add_argument("--watch", type=int, metavar="SECONDS")
    args = parser.parse_args()
    if args.watch is not None and args.watch < 1:
        parser.error("--watch must be positive")
    while True:
        try:
            report = inspect(args.home, args.port)
        except (OSError, HTTPException, ValueError, KeyError, TypeError, RuntimeError) as exc:
            report = {"status": "critical", "error": str(exc)}
        print(json.dumps(report, ensure_ascii=False), flush=True)
        if args.watch is None:
            return {"ok": 0, "warning": 1, "critical": 2}[report["status"]]
        time.sleep(args.watch)


if __name__ == "__main__":
    raise SystemExit(main())
