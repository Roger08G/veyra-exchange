// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ExternalFixture} from "../support/ExternalFixture.sol";
import {ILoans} from "../../src/interface/ILoans.sol";
import {IRiskEngine} from "../../src/interface/IRiskEngine.sol";
import {ILiquidations} from "../../src/interface/ILiquidations.sol";
import {IExternalMarket} from "../../src/interface/IExternalMarket.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {Access} from "../../src/security/Access.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {Loans} from "../../src/modules/Loans.sol";

contract RiskControlsTest is ExternalFixture {
    uint256 private id;
    IRiskEngine private engine;

    function setUp() public override {
        super.setUp();
        provide(5000e18);
        id = borrow(BORROWER, 800e18, 1e8);
        fund(BORROWER, collateral, 1e8);
        fund(BORROWER, debt, 100e18);
        fund(LIQUIDATOR, debt, 2000e18);
        engine = v.riskEngine();
        numerator.setAnswer(1100e8);
        v.refreshPrice();
    }

    function testOnlyOwnerCanAdjustActiveLoan() public {
        vm.expectRevert(Loans.NotBorrower.selector);
        v.addCollateral(id, 1);
        vm.expectRevert(Loans.NotBorrower.selector);
        v.removeCollateral(id, 1);
        vm.startPrank(BORROWER);
        vm.expectRevert(ILoans.InvalidCollateralChange.selector);
        v.addCollateral(id, 0);
        vm.expectRevert(ILoans.InvalidCollateralChange.selector);
        v.removeCollateral(id, 0);
        vm.expectRevert(ILoans.InvalidCollateralChange.selector);
        v.removeCollateral(id, 1e8);
        vm.expectPartialRevert(Accounts.InsufficientAvailable.selector);
        v.addCollateral(id, 1e8 + 1);
        vm.expectRevert(Loans.SelfLiquidation.selector);
        v.liquidateBounded(id, 800e18, 1, block.timestamp);
        v.repayAll(id);
        vm.expectRevert(Loans.InactiveLoan.selector);
        v.addCollateral(id, 1);
        vm.expectRevert(Loans.InactiveLoan.selector);
        engine.preview(id);
        vm.stopPrank();
    }

    function testPausePermissionsBlockExposureButAllowRescueWithoutFeed() public {
        vm.expectPartialRevert(Access.Unauthorized.selector);
        v.setLiquidationsPaused(true);
        vm.prank(v.guardian());
        v.setLiquidationsPaused(true);
        assertTrue(v.liquidationsPaused());
        vm.prank(v.guardian());
        vm.expectPartialRevert(Access.Unauthorized.selector);
        v.setLiquidationsPaused(false);
        vm.prank(v.admin());
        v.resumeOpenings();
        vm.expectRevert(IMarketConfig.OpeningsArePaused.selector);
        v.quoteRate(1);
        vm.expectRevert(ILiquidations.LiquidationsArePaused.selector);
        v.liquidate(id);
        vm.expectRevert(ILiquidations.LiquidationsArePaused.selector);
        v.liquidateBounded(id, 800e18, 1, block.timestamp);
        denominator.setOffline(true);
        vm.startPrank(BORROWER);
        v.addCollateral(id, 1e8);
        v.repay(id, 100e18);
        vm.expectRevert(IMarketConfig.OpeningsArePaused.selector);
        v.removeCollateral(id, 1);
        vm.stopPrank();
        vm.prank(v.admin());
        v.setLiquidationsPaused(false);
        vm.expectRevert("feed unavailable");
        engine.preview(id);
        vm.startPrank(BORROWER);
        vm.expectRevert("feed unavailable");
        v.removeCollateral(id, 1);
        v.repayAll(id);
        vm.stopPrank();
        assertEq(v.available(BORROWER, address(collateral)), 2e8);
    }

    function testBoundedLiquidationRejectsQuoteDriftAndExpiry() public {
        IRiskEngine.Assessment memory q = engine.preview(id);
        assertEq(q.remainingDebt, 400e18);
        assertEq(q.seized, 40_000_000);
        vm.startPrank(LIQUIDATOR);
        vm.expectRevert(ILiquidations.LiquidationLimitExceeded.selector);
        v.liquidateBounded(id, q.repaid - 1, q.seized, block.timestamp);
        vm.expectRevert(ILiquidations.LiquidationLimitExceeded.selector);
        v.liquidateBounded(id, q.repaid, q.seized + 1, block.timestamp);
        vm.expectRevert(ILiquidations.LiquidationLimitExceeded.selector);
        v.liquidateBounded(id, q.repaid, q.seized, block.timestamp - 1);
        vm.stopPrank();
        numerator.setAnswer(950e8);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        engine.preview(id);
        vm.prank(BORROWER);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.removeCollateral(id, 1);
        v.refreshPrice();
        vm.prank(LIQUIDATOR);
        vm.expectRevert(ILiquidations.LiquidationLimitExceeded.selector);
        v.liquidateBounded(id, q.repaid, q.seized, block.timestamp);
        assertEq(v.loan(id).principal, 800e18);
        assertEq(v.totalCollateral(), 1e8);
        assertEq(v.cash(), 4200e18);
        assertEq(v.available(LIQUIDATOR, address(debt)), 2000e18);
    }

    function testOpeningPauseKeepsLiquidationsAndPartialFundingAtomic() public {
        vm.prank(v.guardian());
        v.pauseOpenings();
        vm.expectPartialRevert(Accounts.InsufficientAvailable.selector);
        v.liquidate(id);
        assertEq(v.cash(), 4200e18);
        assertEq(v.loan(id).collateral, 1e8);
        assertEq(v.activeLoanCount(), 1);
        vm.prank(LIQUIDATOR);
        v.liquidateBounded(id, 400e18, 40_000_000, block.timestamp);
        assertEq(v.loan(id).collateral, 60_000_000);
        assertEq(v.loan(id).principal, 400e18);
        assertEq(v.reserve(), 2.4e18);
        assertEq(v.equity(), 5000e18);
    }
}
