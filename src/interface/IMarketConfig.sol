// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IMarketConfig {
    event PricePublished(uint256 price, uint256 timestamp);
    event AssetEnabled(address indexed token, bool enabled);
    event OpeningsPauseChanged(address indexed actor, bool paused);
    error InvalidConfiguration();
    error UnsupportedAsset(address token);
    error AssetDisabled(address token);
    error OutstandingObligations(address token);
    error InvalidPrice();
    error StalePrice();
    error OpeningsArePaused();
    function debtDecimals() external view returns (uint8);
    function collateralDecimals() external view returns (uint8);
    function usd() external view returns (address);
    function eth() external view returns (address);
    function admin() external view returns (address);
    function oracle() external view returns (address);
    function guardian() external view returns (address);
    function maxActiveLoans() external view returns (uint256);
    function openingsPaused() external view returns (bool);
    function pauseOpenings() external;
    function resumeOpenings() external;
    function treasury() external view returns (address);
    function enabled(address token) external view returns (bool);
    function setEnabled(address token, bool value) external;
    function price() external view returns (uint256);
    function priceUpdatedAt() external view returns (uint256);
    /// @param value Minimal debt units per whole collateral token (manual market only).
    function publishPrice(uint256 value) external;
    function parameters()
        external
        view
        returns (
            uint256 planPrice,
            uint256 planDuration,
            uint256 maxPriceAge,
            uint256 maxLtvBps,
            uint256 liquidationLtvBps,
            uint256 bonusBps
        );
}
