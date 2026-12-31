// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MarketCore} from "./MarketCore.sol";
import {Risk} from "../modules/Risk.sol";
import {IERC20} from "../interface/IERC20.sol";
import {IPriceOracle} from "../interface/IPriceOracle.sol";
import {IExternalMarket} from "../interface/IExternalMarket.sol";
import {ChainlinkOracle} from "../oracles/ChainlinkOracle.sol";

/// @notice One isolated pool per pair. No price publisher or privileged parameter setter.
contract ConfiguredVeyra is MarketCore, IExternalMarket {
    constructor(
        Pair memory pair,
        address admin_,
        address guardian_,
        address treasury_,
        Risk.Settings memory risk,
        IPriceOracle.Source memory source
    )
        MarketCore(
            pair.debt,
            pair.collateral,
            admin_,
            address(new ChainlinkOracle(source, pair.debtDecimals, risk.maxAge)),
            guardian_,
            treasury_,
            pair.debtDecimals,
            pair.collateralDecimals,
            risk
        )
    {
        if (
            source.collateralFeed == pair.debt || source.collateralFeed == pair.collateral
                || source.debtFeed == pair.debt || source.debtFeed == pair.collateral
        ) revert InvalidConfiguration();
        _refresh();
    }

    function publishPrice(uint256) external pure {
        revert ManualPriceDisabled();
    }

    function refreshPrice() external nonReentrant returns (uint256 value, uint256 asOf) {
        return _refresh();
    }

    function _refresh() private returns (uint256 value, uint256 asOf) {
        (value, asOf) = IPriceOracle(oracle).read();
        if (asOf < quote.publishedAt) revert StalePrice();
        _recordPrice(value, asOf);
    }

    function _currentPrice() internal view override returns (uint256 value) {
        uint256 asOf;
        (value, asOf) = IPriceOracle(oracle).read();
        if (value != quote.value || asOf != quote.publishedAt) revert RefreshRequired();
    }

    function _requireEnabled(address token) internal view override {
        super._requireEnabled(token);
        if (IERC20(token).decimals() != (token == usd ? debtDecimals : collateralDecimals)) {
            revert AssetDecimalsChanged(token);
        }
    }
}
