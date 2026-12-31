// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IPriceOracle {
    struct Source {
        uint256 chainId;
        address collateralFeed;
        address debtFeed;
        uint8 collateralFeedDecimals;
        uint8 debtFeedDecimals;
        uint256 minPrice;
        uint256 maxPrice;
    }

    error InvalidFeed(address feed);
    error InvalidRound(address feed);
    error PriceOutOfBounds(uint256 value);
    error WrongChain();

    /// @return value Base debt units per whole collateral token, rounded down.
    /// @return asOf Time of the oldest contributing observation.
    function read() external view returns (uint256 value, uint256 asOf);
}

interface IAggregatorV3 {
    function decimals() external view returns (uint8);
    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80);
}
