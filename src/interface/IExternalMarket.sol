// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IVeyra} from "./IVeyra.sol";

interface IExternalMarket is IVeyra {
    struct Pair {
        address debt;
        address collateral;
        uint8 debtDecimals;
        uint8 collateralDecimals;
    }

    error ManualPriceDisabled();
    error RefreshRequired();
    error AssetDecimalsChanged(address token);

    function refreshPrice() external returns (uint256 value, uint256 asOf);
}
