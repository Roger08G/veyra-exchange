// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {IPortfolio} from "../../src/interface/IPortfolio.sol";
import {ILoans} from "../../src/interface/ILoans.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {Risk} from "../../src/modules/Risk.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";

/// @dev EC-04/05/06/07. Reconstruct the book independently, position by position.
contract PortfolioTest is VeyraFixture {
    uint256 private constant T = 60000;
    uint256 private constant DEN = 365 days * 10000;

    function actor(uint256 i) private pure returns (address) {
        return address(uint160(0xB000 + i));
    }

    function setUp() public override {
        super.setUp();
        vm.warp(T);
        publish(2000e6);
        fund(lp, usd, 15001e6);
        vm.prank(lp);
        v.supply(15000e6);
        for (uint256 i; i < 12; ++i) {
            fund(actor(i), eth, 2 ether);
            fund(actor(i), usd, 300e6);
            vm.prank(actor(i));
            v.openLoan(1000e6 + i * 321, 1 ether + i * 0.05 ether);
        }
        fund(liquidator, usd, 5000e6);
    }

    function reconcile() private view {
        uint256 principal;
        uint256 debt;
        uint256 impairment;
        uint256 weight;
        uint256 count = v.activeLoanCount();
        for (uint256 i; i < count; ++i) {
            ILoans.LoanView memory p = v.loan(v.activeLoanIdAt(i));
            principal += p.principal;
            debt += p.debt;
            weight += p.principal * p.annualRateBps;
            uint256 recovery = (p.collateral * v.price() + 1.05 ether - 1) / 1.05 ether;
            if (p.debt > recovery) impairment += p.debt - recovery;
        }
        (uint256 a, uint256 b) = v.portfolioTotals();
        assertEq(a, principal);
        assertEq(b, weight);
        (uint256 drawn, uint256 total, uint256 loss, uint256 cover, uint256 net) = v.riskSnapshot();
        assertEq(drawn, principal);
        assertEq(total, debt);
        assertEq(loss, impairment);
        assertEq(cover, impairment < v.reserve() ? impairment : v.reserve());
        assertEq(net, v.cash() + debt - impairment + cover);
        assertEq(v.equity(), net);
    }

    function testEverySecondMatchesIndividualRoundingAndCrossing() public {
        // Position one crosses into impairment during the first minute.
        publish(1_050_000_050);
        syncMarket(false);
        syncMarket(true);
        assertGt(v.quoteRate(1), 800);
        for (uint256 i; i < 120; ++i) {
            vm.warp(T + i);
            reconcile();
        }
        vm.expectRevert(Risk.ImpairedMarket.selector);
        v.quoteRate(1);
        vm.warp(T + 120);
        vm.expectRevert(abi.encodeWithSelector(IPortfolio.PortfolioNotReady.selector, T + 120, 0, 12));
        v.equity();
        syncMarket(false);
        reconcile();
    }

    function testWindowChangesAndInactivityNeverUseOldPrice() public {
        syncMarket(true);
        publish(2000e6);
        (,,, bool complete) = v.portfolioStatus(true);
        assertTrue(complete);
        publish(1000e6);
        v.syncPortfolio(false, 3);
        v.syncPortfolio(true, 4);
        publish(2000e6);
        (, uint256 current,,) = v.portfolioStatus(false);
        (, uint256 next,,) = v.portfolioStatus(true);
        assertEq(current + next, 0);
        syncMarket(false);
        reconcile();
        vm.warp(T + 365 days);
        vm.prank(actor(0));
        v.repayAll(1);
        syncMarket(false);
        reconcile();
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.quoteRate(1);
        vm.prank(lp);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.redeem(1e6);
        publish(2000e6);
        reconcile();
    }

    function testModifiedPrefixSwapAndUnprocessedClose() public {
        vm.warp(T + 13);
        publish(600e6);
        v.syncPortfolio(false, 4);
        v.syncPortfolio(true, 7);
        vm.prank(actor(0));
        v.repay(1, 111e6);
        vm.prank(actor(7));
        v.repayAll(8);
        vm.prank(liquidator);
        v.liquidate(3);
        assertEq(v.activeLoanIdAt(2), 11);
        (, uint256 done, uint256 required,) = v.portfolioStatus(false);
        assertEq(done, 4);
        assertEq(required, 10);
        syncMarket(false);
        syncMarket(true);
        reconcile();
        vm.warp(T + 32);
        vm.prank(actor(1));
        v.repay(2, 7);
        vm.prank(actor(11));
        v.repayAll(12);
        reconcile();
        vm.warp(T + 113);
        reconcile();
    }

    function testOpenDuringNextPageAndRefreshIdempotent() public {
        v.syncPortfolio(true, 6);
        vm.warp(T + 29);
        fund(borrower, eth, 1 ether);
        vm.prank(borrower);
        v.openLoan(100e6, 1 ether);
        (, uint256 done, uint256 required,) = v.portfolioStatus(true);
        assertEq(done, 6);
        assertEq(required, 13);
        syncMarket(true);
        vm.warp(T + 60);
        (uint256 count, bool complete) = v.syncPortfolio(false, 1);
        assertEq(count, 13);
        assertTrue(complete);
        reconcile();
    }

    function testUnfinishedValuationBlocksOnlyDependentOperations() public {
        vm.prank(lp);
        v.requestRedemption(14000e6);
        publish(1900e6);
        vm.prank(liquidator);
        v.syncPortfolio(false, 1);
        bytes memory reason = abi.encodeWithSelector(IPortfolio.PortfolioNotReady.selector, T, 1, 12);
        vm.expectRevert(reason);
        v.processRedemption();
        vm.startPrank(lp);
        vm.expectRevert(reason);
        v.supply(1e6);
        assertEq(v.available(lp, address(usd)), 1e6);
        v.cancelRedemption();
        vm.expectRevert(reason);
        v.redeem(1e6);
        vm.stopPrank();
        vm.expectRevert(reason);
        v.quoteRate(100e6);
        vm.prank(actor(1));
        v.repay(2, 100e6);
        syncMarket(false);
        reconcile();
    }

    function testPageBoundsAndIndividualConsistency() public {
        vm.expectRevert(IPortfolio.InvalidBatchSize.selector);
        v.syncPortfolio(false, 0);
        vm.expectRevert(IPortfolio.InvalidBatchSize.selector);
        v.syncPortfolio(false, 65);
        vm.expectRevert(IPortfolio.InvalidBatchSize.selector);
        v.portfolioPage(0, 0);
        vm.expectRevert(IPortfolio.InvalidBatchSize.selector);
        v.portfolioPage(1, 65);
        assertEq(v.portfolioPage(type(uint256).max, 64).length, 0);
        IPortfolio.PositionSummary[] memory page = v.portfolioPage(9, 64);
        assertEq(page.length, 3);
        for (uint256 i; i < 3; ++i) {
            assertEq(page[i].id, 10 + i);
            assertEq(page[i].status, 1);
            assertEq(page[i].debt, v.loan(10 + i).debt);
            assertEq(page[i].annualRateBps, v.loan(10 + i).annualRateBps);
        }
    }

    function testReopenAtDirectLimitAndEmptyBook() public {
        vm.warp(T + 132);
        for (uint256 i; i < 4; ++i) {
            vm.prank(actor(i));
            v.repayAll(i + 1);
        }
        reconcile();
        vm.prank(actor(0));
        v.openLoan(500e6, 1 ether);
        (,,, bool complete) = v.portfolioStatus(false);
        assertTrue(complete);
        reconcile();
        syncMarket(true);
        for (uint256 i = 4; i < 12; ++i) {
            vm.prank(actor(i));
            v.repayAll(i + 1);
        }
        vm.prank(actor(0));
        v.repayAll(13);
        reconcile();
        vm.prank(actor(0));
        v.openLoan(300e6, 1 ether);
        vm.warp(T + 202);
        reconcile();
    }

    function testFuzzRemaindersAcrossPreparedWindows(uint32 secondsSeed, uint32 amountSeed, uint32 priceSeed) public {
        uint256 start = T + uint256(secondsSeed % 525600) * 60;
        vm.warp(start + 7);
        publish(500e6 + uint256(priceSeed) % 1500e6);
        v.syncPortfolio(false, 5);
        v.syncPortfolio(true, 1);
        vm.prank(actor(0));
        v.repay(1, 1 + uint256(amountSeed) % 500e6);
        syncMarket(false);
        syncMarket(true);
        vm.warp(start + 49);
        reconcile();
        vm.warp(start + 101);
        reconcile();
    }

    function testIndependentMaturityAtEveryPackedWordBoundary() public {
        for (uint256 i; i < 60; i += 12) {
            vm.warp(T + i + 11);
            (uint256 principal, uint256 debt,,,) = v.riskSnapshot();
            uint256 interest;
            for (uint256 j; j < 12; ++j) {
                uint256 p = 1000e6 + j * 321;
                interest += p * v.loan(j + 1).annualRateBps * (i + 11) / DEN;
            }
            assertEq(debt, principal + interest);
        }
    }
}

contract PortfolioExposureTest is VeyraFixture {
    function testFullMarketCapAcrossPackedWordsAndLosses() public {
        vm.warp(600);
        publish(2000e6);
        fund(lp, usd, 1_111_112e6);
        vm.prank(lp);
        v.supply(1_111_112e6);
        uint256[10] memory rates;
        uint256 weight;
        for (uint256 i; i < 10; ++i) {
            address who = address(uint160(50000 + i));
            fund(who, eth, 100 ether);
            vm.prank(who);
            uint256 id = v.openLoan(100_000e6, 100 ether);
            rates[i] = v.loan(id).annualRateBps;
            weight += rates[i] * 100_000e6;
        }
        (uint256 principal, uint256 recorded) = v.portfolioTotals();
        assertEq(principal, 1_000_000e6);
        assertEq(recorded, weight);
        assertEq(rates[9], 1400);
        publish(525e6);
        syncMarket(false);
        syncMarket(true);
        for (uint256 elapsed; elapsed < 120; ++elapsed) {
            vm.warp(600 + elapsed);
            uint256 nominal = principal;
            for (uint256 j; j < 10; ++j) {
                nominal += 100_000e6 * rates[j] * elapsed / (365 days * 10000);
            }
            (, uint256 debt, uint256 loss, uint256 cover, uint256 equity) = v.riskSnapshot();
            assertEq(debt, nominal);
            assertEq(loss, nominal - 500_000e6);
            assertEq(cover, 2000e6);
            assertEq(equity, 613_112e6);
        }
    }

    function testRollbackRestoresBothWindowsAfterRepaymentOrLiquidation() public {
        vm.warp(1);
        publish(2000e6);
        fund(lp, usd, 5000e6);
        vm.prank(lp);
        v.supply(5000e6);
        fund(borrower, eth, 1 ether);
        vm.prank(borrower);
        v.openLoan(1000e6, 1 ether);
        publish(525e6);
        syncMarket(false);
        syncMarket(true);
        vm.prank(borrower);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd)));
        v.repayAll(1);
        vm.prank(liquidator);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, liquidator, address(usd)));
        v.liquidate(1);
        (, uint256 debt, uint256 loss,, uint256 equity) = v.riskSnapshot();
        assertEq(debt, 1000e6);
        assertEq(loss, 500e6);
        assertEq(equity, 4502e6);
        vm.warp(60);
        (uint256 principal, uint256 later,,, uint256 value) = v.riskSnapshot();
        assertEq(principal, 1000e6);
        assertEq(later, v.loan(1).debt);
        assertEq(value, equity);
    }
}
