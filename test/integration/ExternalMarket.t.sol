// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ConfiguredVeyra} from "../../src/core/ConfiguredVeyra.sol";
import {Loans} from "../../src/modules/Loans.sol";
import {Risk} from "../../src/modules/Risk.sol";
import {IPortfolio} from "../../src/interface/IPortfolio.sol";
import {ExternalFixture} from "../support/ExternalFixture.sol";

contract ExternalMarketTest is ExternalFixture {
    // EC-01/02/03/04/05/06/08: amounts remain in native atomic units.
    function testPlanPaymentsOpeningReserveAndFullRepayment() public {
        provide(5000e18);
        fund(BORROWER, debt, 200e18);
        vm.startPrank(BORROWER);
        v.subscribe();
        assertEq(v.pay(LP, 100e18), 99.95e18);
        vm.stopPrank();
        uint256 id = borrow(BORROWER, 1000e18, 1e8);
        assertEq(v.loan(id).openingFeeBps, 50);
        assertEq(v.loan(id).annualRateBps, 700);
        assertEq(v.reserve(), 1.5e18);
        assertEq(v.retained(address(debt)), 13.55e18);
        assertEq(v.totalCollateral(), 1e8);
        vm.warp(block.timestamp + 365 days);
        vm.prank(BORROWER);
        assertEq(v.repayAll(id), 1070e18);
        assertEq(v.available(BORROWER, address(collateral)), 1e8);
        assertEq(v.cash(), 5070e18);
        vm.prank(address(13));
        v.withdrawRevenue(address(debt), 13.55e18);
        assertEq(debt.balanceOf(address(13)), 13.55e18);
        assertEq(debt.balanceOf(address(v)), v.cash() + v.reserve() + v.totalAvailable(address(debt)));
    }

    // EC-05/07: exact inequalities with a non-default bonus and 8 collateral decimals.
    function testLiquidationThresholdAndSeizure() public {
        provide(4000e18);
        fund(BORROWER, collateral, 1e8);
        vm.startPrank(BORROWER);
        vm.expectRevert(Loans.OpeningLtvExceeded.selector);
        v.openLoan(1000e18 + 1, 1e8);
        uint256 id = v.openLoan(700e18, 1e8);
        vm.stopPrank();
        fund(LIQUIDATOR, debt, 1000e18);
        numerator.setAnswer(1000e8);
        v.refreshPrice();
        vm.prank(LIQUIDATOR);
        vm.expectRevert(Loans.NotLiquidatable.selector);
        v.liquidate(id);
        numerator.setAnswer(1000e8 - 1);
        v.refreshPrice();
        vm.prank(LIQUIDATOR);
        v.liquidate(id);
        assertEq(v.available(LIQUIDATOR, address(collateral)), 38_500_001);
        assertEq(v.loan(id).collateral, 61_499_999);
        assertEq(v.loan(id).debt, 350e18);
        assertEq(v.available(BORROWER, address(collateral)), 0);
        assertGe(v.riskEngine().preview(id).healthBps, 10_000);
        assertEq(v.uncoveredLoss(), 0);
    }

    function testIndependentMarketsAndPerMarketLimits() public {
        risk.loanCap = 500e18;
        risk.marketCap = 700e18;
        risk.maxActive = 2;
        risk.baseRate = 400;
        ConfiguredVeyra original = v;
        v = createMarket();
        provide(1000e18);
        assertEq(v.maxActiveLoans(), 2);
        assertEq(v.quoteRate(500e18), 400);
        vm.expectRevert(Risk.ExposureLimit.selector);
        v.quoteRate(500e18 + 1);
        borrow(BORROWER, 500e18, 1e8);
        vm.expectRevert(Risk.ExposureLimit.selector);
        v.quoteRate(200e18 + 1);
        assertEq(v.quoteRate(175e18), 900);
        borrow(LIQUIDATOR, 175e18, 1e8);
        vm.expectRevert(Loans.ActiveLoanLimitReached.selector);
        v.quoteRate(1);
        assertEq(original.activeLoanCount(), 0);
        assertEq(original.cash(), 0);
        assertEq(original.totalCollateral(), 0);
        assertEq(original.maxActiveLoans(), 1000);
        assertTrue(original.oracle() != v.oracle());
        numerator.setAnswer(1800e8);
        v.refreshPrice();
        assertEq(original.price(), 2000e18);
    }

    // EC-04/07: exercise deltas greater than 2^21 in every lane, including impaired positions.
    function testWidePortfolioMatchesAllPositionsOverBothMinutesAtFullExposure() public {
        provide(1_250_000e18);
        for (uint256 i; i < 10; ++i) {
            borrow(address(uint160(500 + i)), 100_000e18, 100e8);
        }
        v.syncPortfolio(true, 64);
        numerator.setAnswer(500e8);
        v.refreshPrice();
        (, uint256 processed,,) = v.portfolioStatus(true);
        assertEq(processed, 0);
        v.syncPortfolio(false, 4);
        vm.expectPartialRevert(IPortfolio.PortfolioNotReady.selector);
        v.equity();
        v.syncPortfolio(false, 64);
        v.syncPortfolio(true, 64);
        uint256 start = block.timestamp;
        for (uint256 t; t < 120; ++t) {
            vm.warp(start + t);
            uint256 total;
            for (uint256 id = 1; id <= 10; ++id) {
                total += v.loan(id).debt;
            }
            (uint256 principal, uint256 debtTotal, uint256 impairment,,) = v.riskSnapshot();
            assertEq(principal, 1_000_000e18);
            assertEq(debtTotal, total);
            assertEq(impairment, total - 10 * ((uint256(500e18) * 100e8 + 110_000_000 - 1) / 110_000_000));
        }
        fund(LIQUIDATOR, debt, 100_000e18);
        uint256 before = v.equity();
        vm.prank(LIQUIDATOR);
        v.liquidate(1);
        assertEq(v.equity(), before);
        assertEq(v.available(LIQUIDATOR, address(collateral)), 100e8);
        assertGt(v.uncoveredLoss(), 0);
    }
}
