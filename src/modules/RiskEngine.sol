// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IRiskEngine} from "../interface/IRiskEngine.sol";
import {ILoans} from "../interface/ILoans.sol";
import {IVeyra} from "../interface/IVeyra.sol";
import {FullMath} from "../libraries/FullMath.sol";
import {Loans} from "./Loans.sol";

/// @dev EC-05/07. Assessment and execution use the same integer decision, including residual health.
library LiquidationMath {
    uint256 private constant BPS = 10_000;
    uint256 private constant MAX_HEALTH = 1_000_000_000;

    function health(uint256 collateral, uint256 price, uint256 threshold, uint256 denominator)
        internal
        pure
        returns (uint256)
    {
        if (!FullMath.scaledProductLessThan(collateral, price, threshold, denominator, MAX_HEALTH)) {
            return MAX_HEALTH;
        }
        // Split the wide product without truncating the fractional part before applying the threshold.
        uint256 whole = FullMath.mulDiv(collateral, price, denominator);
        uint256 residual = mulmod(collateral, price, denominator);
        return whole * threshold + FullMath.mulDiv(residual, threshold, denominator);
    }

    function ceilDiv(uint256 amount, uint256 divisor) internal pure returns (uint256) {
        return (amount - 1) / divisor + 1;
    }

    function settlement(
        IRiskEngine.Assessment memory q,
        uint256 collateral,
        uint256 bonusScale,
        uint256 unit,
        uint256 threshold,
        uint256 debtUnit
    ) internal pure {
        (uint256 payment, bool seizeAll) = Loans.recoverable(collateral, q.price, q.debt, bonusScale);
        if (!seizeAll && q.debt >= 2 * debtUnit) {
            uint256 half = q.debt / 2;
            uint256 award = FullMath.mulDivUp(half, bonusScale, q.price);
            uint256 left = q.debt - half;
            // A partial close must cure the breach after rounding and cannot recognize a loss.
            if (
                award < collateral
                    && !FullMath.scaledProductLessThan(collateral - award, q.price, threshold, left, unit * BPS)
            ) {
                q.repaid = half;
                q.seized = award;
                q.remainingDebt = left;
                return;
            }
        }
        q.repaid = payment;
        q.badDebt = q.debt - payment;
        q.seized = seizeAll ? collateral : FullMath.mulDivUp(payment, bonusScale, q.price);
        q.returnedCollateral = collateral - q.seized;
        q.remainingDebt = 0;
    }
}

/// @notice One read-only calculator per market. Holds no assets or mutable parameters.
contract RiskEngine is IRiskEngine {
    IVeyra public immutable market;

    constructor() {
        market = IVeyra(msg.sender);
    }

    function preview(uint256 id) external view returns (Assessment memory q) {
        q.price = market.validatedPrice();
        ILoans.LoanView memory p = market.loan(id);
        if (p.status != uint8(Loans.Status.Active)) revert Loans.InactiveLoan();
        (,,, uint256 maxLtv, uint256 threshold, uint256 bonus) = market.parameters();
        uint256 unit = 10 ** uint256(market.collateralDecimals());
        q.debt = p.debt;
        q.remainingDebt = p.debt;
        // At 1e23 principal per loan, 14% APR and uint64 seconds, debt * 1e18 * 10000 fits uint256.
        uint256 scaled = p.debt * unit;
        q.healthBps = LiquidationMath.health(p.collateral, q.price, threshold, scaled);
        uint256 numerator = scaled * 10_000;
        q.minimumSafePrice = LiquidationMath.ceilDiv(LiquidationMath.ceilDiv(numerator, threshold), p.collateral);
        q.requiredCollateral = LiquidationMath.ceilDiv(LiquidationMath.ceilDiv(numerator, maxLtv), q.price);
        if (q.price < q.minimumSafePrice) {
            LiquidationMath.settlement(
                q, p.collateral, unit * (10_000 + bonus) / 10_000, unit, threshold, 10 ** uint256(market.debtDecimals())
            );
        }
    }
}
