"""Independent, integer-only EC-05 and EC-07 model for one block of portfolio pages."""


def ceil_ratio(numerator, denominator):
    return (numerator + denominator - 1) // denominator


def assess(debt, collateral, price, debt_unit, collateral_unit, max_ltv, threshold, bonus_scale):
    scaled = debt * collateral_unit * 10_000
    payment = seized = loss = returned = 0
    remaining = debt
    if scaled > collateral * price * threshold:
        half = debt // 2
        award = ceil_ratio(half * bonus_scale, price)
        if (half >= debt_unit and award < collateral and
                (debt - half) * collateral_unit * 10_000 <= (collateral - award) * price * threshold):
            payment, seized, remaining = half, award, debt - half
        else:
            payment = min(debt, ceil_ratio(collateral * price, bonus_scale))
            seized = min(collateral, ceil_ratio(payment * bonus_scale, price))
            loss, returned, remaining = debt - payment, collateral - seized, 0
    return {
        "debt": debt, "price": price,
        "healthBps": min(1_000_000_000, collateral * price * threshold // (debt * collateral_unit)),
        "minimumSafePrice": ceil_ratio(scaled, collateral * threshold),
        "requiredCollateral": ceil_ratio(scaled, price * max_ltv),
        "repaid": payment, "seized": seized, "badDebt": loss,
        "returnedCollateral": returned, "remainingDebt": remaining,
    }


def scenarios(positions, price, collateral_unit, threshold, bonus_scale, reserve):
    """Apply a uniform shock at fixed debt, before any transactions. Keep the executable price positive."""
    results = []
    for drop in (1000, 2000, 4000):
        shocked = max(1, price * (10_000 - drop) // 10_000)
        eligible = loss = 0
        for _, _, _, _, debt, collateral, _ in positions:
            eligible += int(debt * collateral_unit * 10_000 > collateral * shocked * threshold)
            loss += max(0, debt - ceil_ratio(collateral * shocked, bonus_scale))
        results.append({"dropBps": drop, "price": shocked, "eligible": eligible, "impairment": loss,
                        "covered": min(loss, reserve), "uncovered": max(0, loss - reserve)})
    return results
