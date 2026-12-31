// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {ILoans} from "../../src/interface/ILoans.sol";
import {ILiquidations} from "../../src/interface/ILiquidations.sol";
import {IRiskEngine} from "../../src/interface/IRiskEngine.sol";
import {Loans} from "../../src/modules/Loans.sol";

contract RiskLifecycleTest is VeyraFixture {
    uint256 private id;
    IRiskEngine private engine;

    function setUp() public override {
        super.setUp();
        vm.warp(60_000);
        publish(3000e6);
        fund(lp, usd, 20_000e6);
        vm.prank(lp);
        v.supply(20_000e6);
        fund(borrower, eth, 3 ether);
        fund(borrower, usd, 200e6);
        fund(liquidator, usd, 5000e6);
        vm.prank(borrower);
        id = v.openLoan(1600e6, 1 ether);
        engine = v.riskEngine();
    }

    // EC-05 / CL-18 and CL-19. Withdrawal uses projected debt and maxLtv, never the liquidation threshold.
    function testRescueAndReleaseAtExactOpeningLimit() public {
        publish(1000e6);
        assertGt(engine.preview(id).badDebt, 0);
        uint256 before = v.equity();
        vm.startPrank(borrower);
        vm.expectEmit(true, true, false, true, address(v));
        emit ILoans.CollateralChanged(id, borrower, true, 2 ether, 3 ether);
        v.addCollateral(id, 2 ether);
        assertGt(v.equity(), before);
        IRiskEngine.Assessment memory q = engine.preview(id);
        assertEq(q.healthBps, 14_062);
        assertEq(q.repaid, 0);
        assertEq(q.minimumSafePrice, 711_111_112);
        assertEq(q.requiredCollateral, 2_666_666_666_666_666_667);
        uint256 free = 3 ether - q.requiredCollateral;
        vm.expectRevert(ILoans.InvalidCollateralChange.selector);
        v.removeCollateral(id, free + 1);
        v.removeCollateral(id, free);
        vm.stopPrank();
        assertEq(v.totalCollateral(), q.requiredCollateral);
        assertEq(v.available(borrower, address(eth)), free);
        assertEq(v.totalCollateral() + v.totalAvailable(address(eth)), eth.balanceOf(address(v)));
        vm.warp(60_100);
        assertGt(engine.preview(id).requiredCollateral, q.requiredCollateral);
    }

    // EC-07 / INV-05, INV-08. A half settlement preserves the same ID and no loss touches the reserve.
    function testHalfThenSecondShockAndBadDebt() public {
        publish(2000e6);
        IRiskEngine.Assessment memory q = engine.preview(id);
        assertEq(q.healthBps, 9375);
        assertEq(q.repaid, 800e6);
        assertEq(q.seized, 0.42 ether);
        assertEq(q.remainingDebt, 800e6);
        assertEq(q.badDebt, 0);
        uint256 before = v.reserve();
        vm.expectEmit(true, true, true, true, address(v));
        emit ILiquidations.PartiallyLiquidated(
            id, liquidator, borrower, 0, 800e6, 0.42 ether, 800e6, 0.58 ether, 2000e6
        );
        vm.prank(liquidator);
        v.liquidateBounded(id, q.repaid, q.seized, block.timestamp);
        assertEq(v.activeLoan(borrower), id);
        assertEq(v.loan(id).collateral, 0.58 ether);
        assertEq(v.available(liquidator, address(eth)), q.seized);
        assertEq(v.available(borrower, address(eth)), 2 ether);
        assertEq(v.reserve(), before);
        assertEq(v.equity(), 20_000e6);
        assertEq(v.totalCollateral(), 0.58 ether);
        assertEq(v.cash(), 19_200e6);
        vm.prank(liquidator);
        vm.expectRevert(Loans.NotLiquidatable.selector);
        v.liquidate(id);
        publish(1750e6);
        q = engine.preview(id);
        assertEq(q.remainingDebt, 400e6);
        vm.prank(liquidator);
        v.liquidate(id);
        assertEq(v.loan(id).principal, 400e6);
        publish(525e6);
        q = engine.preview(id);
        assertEq(q.remainingDebt, 0);
        assertEq(q.repaid, 170e6);
        assertEq(q.badDebt, 230e6);
        uint256 equity = v.equity();
        vm.prank(liquidator);
        v.liquidate(id);
        assertEq(v.equity(), equity);
        assertEq(v.reserve(), 0);
        assertEq(v.uncoveredLoss(), 230e6 - before);
        assertEq(v.activeLoanCount(), 0);
        assertEq(v.totalCollateral(), 0);
        assertEq(v.available(liquidator, address(eth)), 1 ether);
    }

    function testPartialIncludesInterestPreservesCarryAndBothWindows() public {
        vm.warp(60_137);
        publish(2000e6);
        syncMarket(false);
        syncMarket(true);
        ILoans.LoanView memory prior = v.loan(id);
        IRiskEngine.Assessment memory q = engine.preview(id);
        assertGt(prior.remainder, 0);
        assertGt(prior.interest, 0);
        vm.prank(liquidator);
        v.liquidate(id);
        ILoans.LoanView memory current = v.loan(id);
        assertEq(current.principal, prior.debt - q.repaid);
        assertEq(current.interest, 0);
        assertEq(current.remainder, prior.remainder);
        assertEq(current.annualRateBps, prior.annualRateBps);
        assertEq(v.loanOpenedAt(id), 60_000);
        vm.prank(borrower);
        v.addCollateral(id, 0.5 ether);
        vm.prank(borrower);
        v.removeCollateral(id, 0.1 ether);
        for (uint256 t = 60_137; t < 60_240; ++t) {
            vm.warp(t);
            (uint256 principal, uint256 debt, uint256 loss,,) = v.riskSnapshot();
            assertEq(principal, current.principal);
            assertEq(debt, v.loan(id).debt);
            assertEq(loss, 0);
        }
        vm.prank(borrower);
        v.repayAll(id);
        assertEq(v.available(borrower, address(eth)), 3 ether - q.seized);
        assertEq(v.activeLoanCount(), 0);
    }

    function testLiquidityAndRiskSurvivePartialPrefixChanges() public {
        for (uint160 i; i < 10; ++i) {
            address who = address(200 + i);
            fund(who, eth, 1 ether);
            vm.prank(who);
            v.openLoan(100e6, 1 ether);
        }
        publish(2000e6);
        v.syncPortfolio(false, 4);
        v.syncPortfolio(true, 3);
        vm.prank(liquidator);
        v.liquidate(id);
        vm.prank(borrower);
        v.addCollateral(id, 1 ether);
        vm.prank(borrower);
        v.removeCollateral(id, 0.5 ether);
        syncMarket(false);
        syncMarket(true);
        assertEq(v.activeLoanCount(), 11);
        for (uint256 t; t < 120; ++t) {
            vm.warp(60_000 + t);
            (uint256 principal, uint256 debt, uint256 loss,,) = v.riskSnapshot();
            assertEq(principal, 1800e6);
            assertEq(debt, v.loan(id).debt + 10 * v.loan(2).debt);
            assertEq(loss, 0);
        }
    }
}
