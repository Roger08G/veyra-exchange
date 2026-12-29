// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FullMath} from "../libraries/FullMath.sol";

/// @dev EC-04/05/08. Admission uses principal and liquid cash, never projected interest.
library Risk {
    uint256 internal constant LOAN_CAP = 100_000e6;
    uint256 internal constant MARKET_CAP = 1_000_000e6;
    uint256 internal constant UTILIZATION_CAP = 9000;
    uint256 internal constant KINK = 6000;
    uint256 internal constant BASE_RATE = 800;
    uint256 internal constant MAX_RATE = 1400;
    uint256 internal constant RESERVE_BPS = 2000;
    uint256 private constant BPS = 10_000;

    error ExposureLimit();
    error UtilizationLimit();
    error ImpairedMarket();
    error RateLimitExceeded();

    function rate(uint256 cash, uint256 principal, uint256 draw) internal pure returns (uint256) {
        if (draw > LOAN_CAP || principal + draw > MARKET_CAP) revert ExposureLimit();
        uint256 capital = cash + principal;
        if (capital == 0) return BASE_RATE;
        // Ceiling prevents admission a fraction above the cap.
        uint256 utilization = FullMath.mulDivUp(principal + draw, BPS, capital);
        if (utilization > UTILIZATION_CAP) revert UtilizationLimit();
        if (utilization <= KINK) return BASE_RATE;
        return BASE_RATE + (utilization - KINK) * (MAX_RATE - BASE_RATE) / (UTILIZATION_CAP - KINK);
    }

    function reserveShare(uint256 fee) internal pure returns (uint256) {
        return FullMath.mulDiv(fee, RESERVE_BPS, BPS);
    }
}
