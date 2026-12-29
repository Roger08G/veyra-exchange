// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {Risk} from "../../src/modules/Risk.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {Pool} from "../../src/modules/Pool.sol";
import {Redemptions} from "../../src/modules/Redemptions.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {ISolvency} from "../../src/interface/ISolvency.sol";

abstract contract SolvencyFixture is VeyraFixture {
    address internal second = makeAddr("second");
    address internal third = makeAddr("third");

    function setUp() public virtual override {
        super.setUp();
        publish(2000e6);
        fund(borrower, eth, 1 ether);
        fund(liquidator, usd, 2000e6);
    }

    function supplyFor(address user, uint256 amount) internal {
        fund(user, usd, amount);
        vm.prank(user);
        v.supply(amount);
    }
}

contract AdmissionTest is SolvencyFixture {
    function testPostDrawCeilingAndFixedRate() public {
        supplyFor(lp, 1000e6);
        assertEq(v.quoteRate(600e6), 800);
        assertEq(v.quoteRate(600_400_000), 800);
        assertEq(v.quoteRate(600_400_001), 801);
        assertEq(v.quoteRate(750e6), 1100);
        assertEq(v.quoteRate(900e6), 1400);
        vm.expectRevert(Risk.UtilizationLimit.selector);
        v.quoteRate(1000e6);
        vm.expectRevert(Risk.UtilizationLimit.selector);
        v.quoteRate(900e6 + 1);
        vm.startPrank(borrower);
        vm.expectRevert(Risk.RateLimitExceeded.selector);
        v.openLoanBounded(900e6, 1 ether, 1399);
        assertEq(v.reserve(), 0);
        assertEq(v.totalCollateral(), 0);
        uint256 id = v.openLoanBounded(900e6, 1 ether, 1400);
        vm.stopPrank();
        supplyFor(second, 1000e6);
        assertEq(v.quoteRate(1), 800);
        vm.warp(block.timestamp + 365 days);
        assertEq(v.loan(id).debt, 1026e6);
        assertEq(v.loan(id).annualRateBps, 1400);
    }

    function testPrincipalCapsAndReleaseOfHeadroom() public {
        supplyFor(lp, 2_000_000e6);
        vm.expectRevert(Risk.ExposureLimit.selector);
        v.quoteRate(100_000e6 + 1);
        for (uint256 i = 1; i <= 10; ++i) {
            address who = address(uint160(1000 + i));
            fund(who, eth, 100 ether);
            vm.prank(who);
            v.openLoan(100_000e6, 100 ether);
        }
        vm.expectRevert(Risk.ExposureLimit.selector);
        v.quoteRate(1);
        vm.prank(address(1001));
        v.repay(1, 1);
        assertEq(v.quoteRate(1), 800);
    }

    function testSubscriptionDiscountComesFromFeesOnly() public {
        supplyFor(lp, 1000e6);
        fund(second, eth, 1 ether);
        fund(second, usd, 10e6);
        vm.prank(borrower);
        uint256 basic = v.openLoan(300e6, 1 ether);
        vm.startPrank(second);
        v.subscribe();
        uint256 premium = v.openLoan(300e6, 1 ether);
        vm.stopPrank();
        assertEq(v.loan(basic).annualRateBps, v.loan(premium).annualRateBps);
        assertEq(v.available(borrower, address(usd)), 297e6);
        assertEq(v.available(second, address(usd)), 298_500_000);
        assertEq(v.reserve(), 900_000);
        assertEq(v.retained(address(usd)), 13_600_000);
        vm.startPrank(treasury);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientRevenue.selector, address(usd)));
        v.withdrawRevenue(address(usd), 13_600_001);
        v.withdrawRevenue(address(usd), 13_600_000);
        vm.stopPrank();
        assertEq(usd.balanceOf(address(v)), v.cash() + v.reserve() + v.totalAvailable(address(usd)));
        assertEq(v.equity(), 1000e6);
    }

    function testReserveAloneKeepsAssetEnabled() public {
        vm.prank(liquidator);
        v.fundReserve(2000e6);
        assertEq(v.totalAvailable(address(usd)), 0);
        assertEq(v.cash(), 0);
        assertEq(v.retained(address(usd)), 0);
        assertEq(v.equity(), 0);
        assertEq(v.reserve(), 2000e6);
        vm.prank(admin);
        vm.expectRevert(abi.encodeWithSelector(IMarketConfig.OutstandingObligations.selector, address(usd)));
        v.setEnabled(address(usd), false);
    }

    function testReserveRoundsDownPerOpening() public {
        supplyFor(lp, 1000);
        vm.prank(borrower);
        v.openLoan(499, 1 ether);
        assertEq(v.reserve(), 0);
        assertEq(v.retained(address(usd)), 4);
        assertEq(v.available(borrower, address(usd)), 495);
    }
}

contract ImpairmentTest is SolvencyFixture {
    function setUp() public override {
        super.setUp();
        supplyFor(lp, 1000e6);
        vm.prank(borrower);
        v.openLoan(100e6, 1 ether);
    }

    function testOneReserveForTwoLosses() public {
        fund(second, eth, 1 ether);
        vm.prank(second);
        v.openLoan(100e6, 1 ether);
        publish(52_500_000);
        (uint256 principal, uint256 debt, uint256 loss, uint256 covered, uint256 net) = v.riskSnapshot();
        assertEq(principal, 200e6);
        assertEq(debt, 200e6);
        assertEq(loss, 100e6);
        assertEq(covered, 400_000);
        assertEq(net, 900_400_000);
        vm.expectRevert(Risk.ImpairedMarket.selector);
        v.quoteRate(1);
        vm.startPrank(liquidator);
        vm.expectEmit(true, false, false, true, address(v));
        emit ISolvency.LossSettled(2, 50e6, 400_000, 49_600_000);
        v.liquidate(2);
        assertEq(v.equity(), net);
        v.liquidate(1);
        vm.stopPrank();
        assertEq(v.reserve(), 0);
        assertEq(v.uncoveredLoss(), 99_600_000);
        assertEq(v.cash(), net);
        assertEq(v.equity(), net);
    }

    function testRepricingAndRepaymentDoNotSpendReserve() public {
        publish(52_500_000);
        assertEq(v.equity(), 950_200_000);
        publish(2000e6);
        assertEq(v.equity(), 1000e6);
        publish(52_500_000);
        vm.prank(borrower);
        v.repay(1, 50e6);
        assertEq(v.equity(), 1000e6);
        assertEq(v.reserve(), 200_000);
        assertEq(v.uncoveredLoss(), 0);
        assertEq(v.quoteRate(1), 800);
    }

    function testDonationFullyCoversLossWithoutMinting() public {
        publish(52_500_000);
        vm.startPrank(liquidator);
        vm.expectRevert(Pool.ZeroAmount.selector);
        v.fundReserve(0);
        v.fundReserve(50e6);
        assertEq(v.equity(), 1000e6);
        assertEq(v.cash(), 900e6);
        vm.expectRevert(Risk.ImpairedMarket.selector);
        v.quoteRate(1);
        v.liquidate(1);
        vm.stopPrank();
        assertEq(v.cash(), 1000e6);
        assertEq(v.totalShares(), 1000e6);
        assertEq(v.sharesOf(liquidator), 0);
        assertEq(v.reserve(), 200_000);
        assertEq(v.uncoveredLoss(), 0);
    }

    function testRecapitalizationBoundAndCohortReset() public {
        publish(52_500_000);
        vm.startPrank(liquidator);
        vm.expectRevert(Pool.InvalidRecapitalization.selector);
        v.recapitalize(1);
        v.liquidate(1);
        vm.expectRevert(Pool.InvalidRecapitalization.selector);
        v.recapitalize(49_800_001);
        v.recapitalize(10e6);
        vm.stopPrank();
        assertEq(v.available(liquidator, address(usd)), 1940e6);
        assertEq(v.equity(), 960_200_000);
        assertEq(v.totalShares(), 1000e6);
        assertEq(v.uncoveredLoss(), 39_800_000);
        vm.prank(lp);
        assertEq(v.redeem(1000e6), 960_200_000);
        assertEq(v.uncoveredLoss(), 0);
        supplyFor(second, 1e6);
        vm.prank(liquidator);
        vm.expectRevert(Pool.InvalidRecapitalization.selector);
        v.recapitalize(1);
    }

    function testFuzzSameEquityOnRealization(uint256 price, uint256 donation) public {
        price = bound(price, 1, 133_333_333);
        donation = bound(donation, 1, 150e6);
        publish(price);
        vm.startPrank(liquidator);
        v.fundReserve(donation);
        uint256 beforeValue = v.equity();
        uint256 recovery = (price * 100 + 104) / 105;
        uint256 loss = recovery < 100e6 ? 100e6 - recovery : 0;
        uint256 cover = loss < donation + 200_000 ? loss : donation + 200_000;
        assertEq(beforeValue, 1000e6 - loss + cover);
        v.liquidate(1);
        vm.stopPrank();
        assertEq(v.equity(), beforeValue);
        assertEq(v.reserve(), donation + 200_000 - cover);
        assertEq(v.uncoveredLoss(), loss - cover);
    }
}

contract RedemptionTest is SolvencyFixture {
    function setUp() public override {
        super.setUp();
        supplyFor(lp, 150e6);
        supplyFor(second, 40e6);
        supplyFor(third, 10e6);
        vm.prank(borrower);
        v.openLoan(100e6, 1 ether);
    }

    function request(address user, uint256 shares) private {
        vm.prank(user);
        v.requestRedemption(shares);
    }

    function assertQueue(address first, address last, uint256 total) private view {
        (address head, address tail, uint256 pending) = v.redemptionQueue();
        assertEq(head, first);
        assertEq(tail, last);
        assertEq(pending, total);
    }

    function testQueuePreservesPriorityAndResolvesAtExecutionPrice() public {
        vm.expectRevert(Redemptions.UseDirectRedemption.selector);
        request(lp, 100e6);
        request(lp, 150e6);
        vm.expectRevert(Redemptions.AlreadyQueued.selector);
        request(lp, 1);
        request(second, 40e6);
        vm.prank(second);
        vm.expectRevert(Redemptions.QueuePending.selector);
        v.redeem(1);
        vm.expectRevert(Redemptions.QueuePending.selector);
        v.quoteRate(1);
        vm.expectRevert(Pool.InsufficientCash.selector);
        v.processRedemption();
        assertQueue(lp, second, 190e6);
        publish(52_500_000);
        vm.prank(liquidator);
        v.liquidate(1);
        assertEq(v.processRedemption(), 112_650_000);
        assertEq(v.available(lp, address(usd)), 112_650_000);
        assertEq(v.available(address(this), address(usd)), 0);
        assertQueue(second, second, 40e6);
        assertEq(v.processRedemption(), 30_040_000);
        assertQueue(address(0), address(0), 0);
        vm.expectRevert(Redemptions.NotQueued.selector);
        v.processRedemption();
        assertEq(v.quoteRate(1), 800);
    }

    function testUnlinkMiddleTailAndHead() public {
        request(lp, 150e6);
        request(second, 40e6);
        request(third, 10e6);
        vm.expectRevert(Redemptions.NotQueued.selector);
        v.cancelRedemption();
        vm.prank(second);
        v.cancelRedemption();
        (, address next) = v.redemptionRequest(lp);
        assertEq(next, third);
        assertQueue(lp, third, 160e6);
        vm.prank(third);
        v.cancelRedemption();
        assertQueue(lp, lp, 150e6);
        request(second, 40e6);
        vm.prank(lp);
        v.cancelRedemption();
        assertEq(v.processRedemption(), 40e6);
        assertQueue(address(0), address(0), 0);
    }

    function testDustUnlocksWithoutBurn() public {
        request(lp, 150e6);
        request(second, 1);
        vm.prank(lp);
        v.cancelRedemption();
        publish(52_500_000);
        assertEq(v.processRedemption(), 0);
        assertEq(v.sharesOf(second), 40e6);
        assertQueue(address(0), address(0), 0);
    }

    function testStalePriceBlocksTradesButNotCancellation() public {
        request(lp, 150e6);
        fund(third, usd, 10e6);
        vm.warp(block.timestamp + 3601);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.processRedemption();
        assertQueue(lp, lp, 150e6);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        request(second, 1);
        vm.prank(lp);
        v.cancelRedemption();
        vm.startPrank(third);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.supply(1);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.redeem(1);
        vm.stopPrank();
    }
}
