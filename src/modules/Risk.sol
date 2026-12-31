// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FullMath} from "../libraries/FullMath.sol";

/// @dev EC-04/05/08. Admission uses principal and liquid cash, never projected interest.
library Risk {
    uint256 internal constant BASE_RATE = 800;
    uint256 internal constant MAX_RATE = 1400;

    // Set exactly once, before the market accepts any funds.
    struct Settings {
        uint96 loanCap;
        uint96 marketCap;
        uint16 utilizationCap;
        uint16 kink;
        uint16 baseRate;
        uint16 maxRate;
        uint16 reserveBps;
        uint16 maxActive;
        uint16 maxLtv;
        uint16 liquidationLtv;
        uint16 bonus;
        uint32 maxAge;
    }

    function defaults() internal pure returns (Settings memory) {
        return Settings(
            100_000e6,
            1_000_000e6,
            9000,
            6000,
            uint16(BASE_RATE),
            uint16(MAX_RATE),
            2000,
            1000,
            6000,
            7500,
            500,
            1 hours
        );
    }

    function valid(Settings memory s, uint256 unit) internal pure returns (bool) {
        return s.loanCap != 0 && s.loanCap <= 100_000 * unit && s.loanCap <= s.marketCap
            && s.marketCap <= 1_000_000 * unit && s.maxActive > 0 && s.maxActive <= 1000 && s.kink > 0
            && s.kink < s.utilizationCap && s.utilizationCap <= 9000 && s.baseRate > 0 && s.baseRate <= s.maxRate
            && s.maxRate <= MAX_RATE && s.maxLtv > 0 && s.maxLtv < s.liquidationLtv && s.bonus <= BPS
            && s.liquidationLtv * (BPS + s.bonus) < BPS * BPS && s.reserveBps <= BPS && s.maxAge > 0
            && s.maxAge <= 1 days;
    }
    uint256 private constant BPS = 10_000;

    error ExposureLimit();
    error UtilizationLimit();
    error ImpairedMarket();
    error RateLimitExceeded();

    function rate(Settings storage s, uint256 cash, uint256 principal, uint256 draw) internal view returns (uint256) {
        if (draw > s.loanCap || principal + draw > s.marketCap) revert ExposureLimit();
        uint256 capital = cash + principal;
        if (capital == 0) return s.baseRate;
        // Ceiling prevents admission a fraction above the cap.
        uint256 utilization = FullMath.mulDivUp(principal + draw, BPS, capital);
        if (utilization > s.utilizationCap) revert UtilizationLimit();
        if (utilization <= s.kink) return s.baseRate;
        return s.baseRate + (utilization - s.kink) * (s.maxRate - s.baseRate) / (s.utilizationCap - s.kink);
    }

    function reserveShare(Settings storage s, uint256 fee) internal view returns (uint256) {
        return FullMath.mulDiv(fee, s.reserveBps, BPS);
    }
}
