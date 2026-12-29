// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {Pool} from "../../src/modules/Pool.sol";
import {Loans} from "../../src/modules/Loans.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";

/// EC-04 to EC-07. Synthetic library inputs are confined to the harness below.
contract MarketArithmeticHarness {
    using Pool for Pool.State;
    using Loans for Loans.State;
    Pool.State private pool;
    Loans.State private loans;

    function supply(uint256 amount, uint256 equity) external returns (uint256) {
        return pool.supply(msg.sender, amount, equity);
    }

    function redeem(uint256 amount, uint256 equity) external returns (uint256) {
        return pool.redeem(msg.sender, amount, equity);
    }

    function projected(uint256 principal, uint256 interest, uint256 rate, uint256 referenceTime)
        external
        returns (uint256, uint256)
    {
        Loans.Position storage p = loans.positions[1];
        p.status = Loans.Status.Active;
        p.principal = principal;
        p.interest = interest;
        p.annualRateBps = rate;
        p.lastAccrued = referenceTime;
        return loans.projected(1);
    }
}

contract PoolAndCreditCasesTest is VeyraFixture {
    using stdStorage for StdStorage;
    MarketArithmeticHarness private harness;

    function setUp() public override {
        super.setUp();
        harness = new MarketArithmeticHarness();
    }

    function _pool(uint256 amount) private {
        fund(lp, usd, amount);
        vm.prank(lp);
        v.supply(amount);
        publish(2000e6);
        fund(borrower, eth, 1 ether);
    }

    function testPoolInconsistentStatesAndOverflow() public {
        vm.expectRevert(Pool.InvalidPoolState.selector);
        harness.supply(1, 1);
        assertEq(harness.supply(2, 0), 2);
        vm.expectRevert(Pool.InvalidPoolState.selector);
        harness.supply(1, 0);
        vm.expectRevert(Pool.ZeroAmount.selector);
        harness.redeem(1, 0);
        vm.expectRevert(Pool.EquityOverflow.selector);
        harness.supply(1, type(uint256).max);
        vm.expectRevert(Pool.ZeroShares.selector);
        harness.supply(1, 3);
        vm.expectRevert(Pool.ZeroAmount.selector);
        harness.redeem(1, 1);
        assertEq(harness.redeem(2, 2), 2);
    }

    function testPoolUnitsRoundingCashAndAtomicity() public {
        _pool(200);
        vm.prank(borrower);
        uint256 id = v.openLoan(100, 1 ether);
        vm.prank(lp);
        v.redeem(100);
        vm.warp(vm.getBlockTimestamp() + 365 days);
        publish(2000e6);
        fund(liquidator, usd, 10);
        vm.startPrank(liquidator);
        vm.expectRevert(Pool.ZeroAmount.selector);
        v.supply(0);
        vm.expectRevert(Pool.ZeroShares.selector);
        v.supply(1);
        assertEq(v.available(liquidator, address(usd)), 10);
        assertEq(v.supply(2), 1);
        assertEq(v.supply(8), 7);
        vm.expectRevert(Pool.ZeroShares.selector);
        v.redeem(0);
        vm.expectRevert(Pool.InsufficientShares.selector);
        v.redeem(9);
        vm.stopPrank();
        vm.startPrank(lp);
        vm.expectRevert(Pool.InsufficientCash.selector);
        v.redeem(11);
        assertEq(v.sharesOf(lp), 100);
        assertEq(v.redeem(10), 10);
        assertEq(v.cash(), 0);
        vm.stopPrank();
        fund(borrower, usd, 10);
        vm.prank(borrower);
        v.repayAll(id);
        vm.prank(liquidator);
        assertEq(v.redeem(8), 8);
        vm.prank(lp);
        assertEq(v.redeem(90), 100);
        assertEq(v.totalShares(), 0);
        assertEq(v.equity(), 0);
    }

    function testExitBeforeAndAfterLiquidationSharesTheSameMarkedLoss() public {
        _pool(1000e6);
        fund(liquidator, usd, 1000e6);
        vm.prank(liquidator);
        v.supply(1000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        publish(525e6);
        uint256 beforeExit = vm.snapshotState();
        assertEq(v.equity(), 1502e6);
        vm.prank(lp);
        assertEq(v.redeem(1000e6), 751e6);
        fund(liquidator, usd, 500e6);
        vm.prank(liquidator);
        v.liquidate(id);
        assertEq(v.equity(), 751e6);
        vm.prank(liquidator);
        assertEq(v.redeem(1000e6), 751e6);
        assertEq(v.available(lp, address(usd)), 751e6);
        assertTrue(vm.revertToState(beforeExit));
        fund(liquidator, usd, 500e6);
        vm.prank(liquidator);
        v.liquidate(id);
        vm.prank(lp);
        assertEq(v.redeem(1000e6), 751e6);
        vm.prank(liquidator);
        assertEq(v.redeem(1000e6), 751e6);
    }

    function testSyntheticInterestBoundaries() public {
        vm.warp(365 days + 1);
        (uint256 amount, uint256 remainder) = harness.projected(100, 7, 0, 1);
        assertEq(amount, 7);
        assertEq(remainder, 0);
        (amount, remainder) = harness.projected(0, 7, 800, 1);
        assertEq(amount, 7);
        assertEq(remainder, 0);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", 0x11));
        harness.projected(100, 7, 800, vm.getBlockTimestamp() + 1);
    }

    function testOpenUsesCurrentPriceCashCollateralAndWholeUnits() public {
        _pool(2000e6);
        vm.startPrank(borrower);
        vm.expectRevert(Loans.InvalidLoanTerms.selector);
        v.openLoan(0, 1);
        vm.expectRevert(Loans.InvalidLoanTerms.selector);
        v.openLoan(1, 0);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(eth)));
        v.openLoan(1, 1 ether + 1);
        vm.stopPrank();
        publish(1999e6);
        vm.startPrank(borrower);
        vm.expectRevert(Loans.OpeningLtvExceeded.selector);
        v.openLoan(1200e6, 1 ether);
        vm.stopPrank();
        publish(2000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1200e6 - 1, 1 ether);
        assertEq(v.cash(), 800e6 + 1);
        assertEq(v.loan(id).principal, 1200e6 - 1);
        assertEq(v.totalCollateral(), 1 ether);
        fund(liquidator, eth, 1 ether);
        vm.startPrank(liquidator);
        vm.expectRevert(Pool.InsufficientCash.selector);
        v.openLoan(800e6 + 2, 1 ether);
        uint256 tiny = v.openLoan(1, 1 ether);
        assertEq(v.available(liquidator, address(usd)), 1);
        assertEq(v.loan(tiny).principal, 1);
        vm.stopPrank();
        assertEq(v.cash(), 800e6);
    }

    function testInterestFirstOneUnitAndRepaymentAtExecution() public {
        _pool(2000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        fund(borrower, usd, 90e6);
        vm.warp(vm.getBlockTimestamp() + 365 days);
        assertEq(v.loan(id).debt, 1080e6);
        assertEq(v.loan(id).interest, 80e6);
        vm.startPrank(borrower);
        v.repay(id, 1);
        assertEq(v.loan(id).principal, 1000e6);
        v.repay(id, 80e6 - 1);
        assertEq(v.loan(id).interest, 0);
        assertEq(v.equity(), 2080e6);
        v.repay(id, 1000e6 - 1);
        assertEq(v.loan(id).debt, 1);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(v.repayAll(id), 1);
        vm.stopPrank();
        assertEq(v.cash(), 2080e6);
        assertEq(v.retained(address(usd)), 8e6);
        assertEq(v.available(borrower, address(eth)), 1 ether);
    }

    function testPriceRevaluationExpiryAndObservedDebtAtExecution() public {
        _pool(2000e6);
        fund(borrower, usd, 10e6);
        vm.startPrank(borrower);
        v.subscribe();
        vm.stopPrank();
        vm.warp(vm.getBlockTimestamp() + 30 days);
        publish(2000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        assertEq(v.loan(id).annualRateBps, 800);
        publish(3000e6);
        assertEq(v.loan(id).debt, 1000e6);
        assertEq(v.equity(), 2000e6);
        vm.expectRevert(Loans.NotLiquidatable.selector);
        v.liquidate(id);
        uint256 quote = v.loan(id).debt;
        vm.warp(vm.getBlockTimestamp() + 365 days);
        fund(borrower, usd, 10e6);
        vm.prank(borrower);
        v.repay(id, quote);
        assertEq(v.loan(id).principal, 80e6);
        assertEq(v.loan(id).interest, 0);
    }

    function testWalletTokensCannotPayOrPledge() public {
        _pool(2000e6);
        eth.mint(liquidator, 1 ether);
        vm.startPrank(liquidator);
        eth.approve(address(v), 1 ether);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, liquidator, address(eth)));
        v.openLoan(100e6, 1 ether);
        vm.stopPrank();
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        usd.mint(borrower, 1000e6);
        vm.startPrank(borrower);
        usd.approve(address(v), 1000e6);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd)));
        v.repayAll(id);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(eth)));
        v.withdraw(address(eth), 1);
        vm.stopPrank();
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(usd.balanceOf(borrower), 1000e6);
        assertEq(eth.balanceOf(liquidator), 1 ether);
    }

    function testOneWeiCollateralLiquidationAndLaterSurplus() public {
        _pool(10);
        publish(4 ether);
        vm.prank(borrower);
        uint256 id = v.openLoan(2, 1);
        publish(1);
        fund(liquidator, usd, 1);
        vm.prank(liquidator);
        v.liquidate(id);
        assertEq(v.available(liquidator, address(eth)), 1);
        assertEq(v.available(liquidator, address(usd)), 0);
        assertEq(v.cash(), 9);
        assertEq(v.equity(), 9);
        usd.mint(address(v), 1);
        assertEq(v.equity(), 9);
        assertEq(v.loan(id).debt, 0);
        assertEq(v.retained(address(usd)), 0);
        vm.prank(liquidator);
        v.withdraw(address(eth), 1);
        assertEq(eth.balanceOf(liquidator), 1);
        publish(2000e6);
        vm.prank(borrower);
        assertGt(v.openLoan(1, 0.5 ether), id);
    }

    function testSyntheticAccountingFaultsRollbackAllLegs() public {
        _pool(2000e6);
        fund(borrower, usd, 10e6);
        publish(2000e6);
        uint256 max = type(uint256).max;
        bytes32 retained = bytes32(stdstore.target(address(v)).sig("retained(address)").with_key(address(usd)).find());
        vm.store(address(v), retained, bytes32(max));
        vm.startPrank(borrower);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", 0x11));
        v.openLoan(1000e6, 1 ether);
        vm.stopPrank();
        assertEq(v.activeLoanCount(), 0);
        assertEq(v.totalCollateral(), 0);
        assertEq(v.available(borrower, address(eth)), 1 ether);
        assertEq(v.available(borrower, address(usd)), 10e6);
        assertEq(v.cash(), 2000e6);
        vm.store(address(v), retained, bytes32(0));
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);

        bytes32 ethTotal =
            bytes32(stdstore.target(address(v)).sig("totalAvailable(address)").with_key(address(eth)).find());
        vm.store(address(v), ethTotal, bytes32(max));
        vm.startPrank(borrower);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", 0x11));
        v.repayAll(id);
        vm.stopPrank();
        assertEq(v.loan(id).debt, 1000e6);
        assertEq(v.cash(), 1000e6);
        assertEq(v.available(borrower, address(usd)), 1000e6);
        fund(liquidator, usd, 500e6);
        publish(525e6);
        vm.prank(liquidator);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", 0x11));
        v.liquidate(id);
        assertEq(v.activeLoan(borrower), id);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(v.cash(), 1000e6);
        assertEq(v.available(liquidator, address(usd)), 500e6);
        assertEq(v.available(liquidator, address(eth)), 0);

        vm.store(address(v), ethTotal, bytes32(0));
        vm.prank(borrower);
        v.repayAll(id);
        bytes32 usdTotal =
            bytes32(stdstore.target(address(v)).sig("totalAvailable(address)").with_key(address(usd)).find());
        vm.store(address(v), usdTotal, bytes32(max));
        vm.prank(lp);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", 0x11));
        v.redeem(1);
        assertEq(v.totalShares(), 2000e6);
        assertEq(v.sharesOf(lp), 2000e6);
        assertEq(v.cash(), 2000e6);
    }

    function testNoPriceCannotOpenAndOneUnitShortCannotRepayAll() public {
        fund(lp, usd, 2000e6);
        vm.prank(lp);
        v.supply(2000e6);
        fund(borrower, eth, 1 ether);
        vm.prank(borrower);
        vm.expectRevert(IMarketConfig.InvalidPrice.selector);
        v.openLoan(1000e6, 1 ether);
        publish(2000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        fund(borrower, usd, 10e6 - 1);
        vm.prank(borrower);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd)));
        v.repayAll(id);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(v.loan(id).debt, 1000e6);
    }

    function testUnfundedRepayAndLiquidationPreservePosition() public {
        _pool(2000e6);
        vm.prank(borrower);
        uint256 id = v.openLoan(1000e6, 1 ether);
        vm.warp(vm.getBlockTimestamp() + 365 days);
        publish(525e6);
        fund(liquidator, usd, 500e6 - 1);
        vm.startPrank(borrower);
        vm.expectRevert(Loans.SelfLiquidation.selector);
        v.liquidate(id);
        vm.expectRevert(Loans.InvalidRepayment.selector);
        v.repay(id, 0);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd)));
        v.repayAll(id);
        vm.stopPrank();
        vm.prank(liquidator);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, liquidator, address(usd)));
        v.liquidate(id);
        assertEq(v.activeLoan(borrower), id);
        assertEq(v.loan(id).debt, 1080e6);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(v.cash(), 1000e6);
        fund(liquidator, usd, 1);
        vm.prank(liquidator);
        v.liquidate(id);
        assertEq(v.cash(), 1502e6);
        assertEq(v.available(liquidator, address(eth)), 1 ether);
        assertEq(v.loan(id).debt, 0);
        vm.prank(borrower);
        vm.expectRevert(Loans.InactiveLoan.selector);
        v.repay(id, 1);
    }
}
