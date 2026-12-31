// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MarketCore} from "./MarketCore.sol";
import {MarketPrice} from "../modules/MarketPrice.sol";
import {Risk} from "../modules/Risk.sol";
import {Access} from "../security/Access.sol";

/// @notice Reference market with the original six-address deployment and manual quotes.
contract Veyra is MarketCore {
    constructor(address usd_, address eth_, address admin_, address oracle_, address guardian_, address treasury_)
        MarketCore(usd_, eth_, admin_, oracle_, guardian_, treasury_, 6, 18, Risk.defaults())
    {}

    function publishPrice(uint256 value) external nonReentrant {
        Access.requireCaller(oracle);
        _recordPrice(value, block.timestamp);
    }

    function _currentPrice() internal view override returns (uint256) {
        return MarketPrice.current(quote, settings.maxAge);
    }
}
