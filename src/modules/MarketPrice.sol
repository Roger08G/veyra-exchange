// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IMarketConfig} from "../interface/IMarketConfig.sol";

library MarketPrice {
    struct Quote {
        uint256 value;
        uint256 publishedAt;
    }

    function current(Quote storage quote, uint256 maxAge) internal view returns (uint256) {
        if (quote.value == 0) revert IMarketConfig.InvalidPrice();
        if (block.timestamp < quote.publishedAt || block.timestamp - quote.publishedAt > maxAge) {
            revert IMarketConfig.StalePrice();
        }
        return quote.value;
    }
}
