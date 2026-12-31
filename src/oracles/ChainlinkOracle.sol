// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPriceOracle, IAggregatorV3} from "../interface/IPriceOracle.sol";
import {IMarketConfig} from "../interface/IMarketConfig.sol";

/// @notice Immutable direct C/D or cross (C/X)/(D/X) price. The operator verifies feed identities.
contract ChainlinkOracle is IPriceOracle {
    uint256 public immutable chainId;
    address public immutable collateralFeed;
    address public immutable debtFeed;
    uint8 public immutable collateralFeedDecimals;
    uint8 public immutable debtFeedDecimals;
    uint256 public immutable minPrice;
    uint256 public immutable maxPrice;
    uint256 public immutable maxAge;
    uint256 private immutable numeratorScale;
    uint256 private immutable denominatorScale;

    constructor(Source memory source, uint8 debtDecimals, uint256 age) {
        if (block.chainid != source.chainId) revert WrongChain();
        if (
            source.minPrice == 0 || source.maxPrice <= source.minPrice || debtDecimals < 6 || debtDecimals > 18
                || age == 0 || age > 1 days
        ) revert IMarketConfig.InvalidConfiguration();
        if (source.collateralFeed.code.length == 0 || source.collateralFeedDecimals > 18) {
            revert InvalidFeed(source.collateralFeed);
        }
        if (
            source.debtFeed == source.collateralFeed || source.debtFeedDecimals > 18
                || (source.debtFeed == address(0) ? source.debtFeedDecimals != 0 : source.debtFeed.code.length == 0)
        ) {
            revert InvalidFeed(source.debtFeed);
        }
        chainId = source.chainId;
        collateralFeed = source.collateralFeed;
        debtFeed = source.debtFeed;
        collateralFeedDecimals = source.collateralFeedDecimals;
        debtFeedDecimals = source.debtFeedDecimals;
        minPrice = source.minPrice;
        maxPrice = source.maxPrice;
        maxAge = age;
        numeratorScale = 10 ** uint256(debtDecimals + source.debtFeedDecimals);
        denominatorScale = 10 ** uint256(source.collateralFeedDecimals);
    }

    function read() external view returns (uint256 value, uint256 asOf) {
        if (block.chainid != chainId) revert WrongChain();
        (uint256 numerator, uint256 timestamp) = _observe(collateralFeed, collateralFeedDecimals);
        asOf = timestamp;
        uint256 denominator = 1;
        if (debtFeed != address(0)) {
            (denominator, timestamp) = _observe(debtFeed, debtFeedDecimals);
            if (timestamp < asOf) asOf = timestamp;
        }
        // A single division avoids double rounding. Both products are <= (2^128 - 1) * 1e36.
        value = numerator * numeratorScale / (denominator * denominatorScale);
        if (value < minPrice || value > maxPrice) revert PriceOutOfBounds(value);
    }

    function _observe(address feed, uint8 precision) private view returns (uint256 answer, uint256 asOf) {
        IAggregatorV3 aggregator = IAggregatorV3(feed);
        if (aggregator.decimals() != precision) revert InvalidFeed(feed);
        (uint80 id, int256 data, uint256 started, uint256 updated, uint80 answered) = aggregator.latestRoundData();
        if (
            id == 0 || answered < id || data <= 0 || uint256(data) > type(uint128).max || started == 0
                || started > updated || updated > block.timestamp
        ) revert InvalidRound(feed);
        if (block.timestamp - updated > maxAge) revert IMarketConfig.StalePrice();
        return (uint256(data), updated);
    }
}
