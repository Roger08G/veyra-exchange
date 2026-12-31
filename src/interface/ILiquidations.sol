// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IRiskEngine} from "./IRiskEngine.sol";

interface ILiquidations {
    error LiquidationsArePaused();
    error LiquidationLimitExceeded();
    event LiquidationsPauseChanged(address indexed actor, bool paused);
    event PartiallyLiquidated(
        uint256 indexed id,
        address indexed liquidator,
        address indexed borrower,
        uint256 interestPaid,
        uint256 principalPaid,
        uint256 seized,
        uint256 remainingDebt,
        uint256 remainingCollateral,
        uint256 executionPrice
    );
    function riskEngine() external view returns (IRiskEngine);
    function validatedPrice() external view returns (uint256);
    function liquidationsPaused() external view returns (bool);
    function setLiquidationsPaused(bool value) external;
    function liquidateBounded(uint256 id, uint256 maxRepayment, uint256 minSeized, uint256 deadline) external;

    event Liquidated(
        uint256 indexed id,
        address indexed liquidator,
        address indexed borrower,
        uint256 debt,
        uint256 repaid,
        uint256 interestPaid,
        uint256 principalPaid,
        uint256 badDebt,
        uint256 seized,
        uint256 returnedCollateral,
        uint256 executionPrice
    );
    function liquidate(uint256 id) external;
}
