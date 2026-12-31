// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {IPriceOracle} from "../../src/interface/IPriceOracle.sol";
import {IExternalMarket} from "../../src/interface/IExternalMarket.sol";
import {ExternalFixture} from "../support/ExternalFixture.sol";

contract ExternalOracleTest is ExternalFixture {
    function testReaderValidatesDeploymentNetworkAndBothFeeds() public {
        uint256 chain = block.chainid;
        vm.chainId(chain + 1);
        vm.expectRevert(IPriceOracle.WrongChain.selector);
        v.refreshPrice();
        vm.chainId(chain);
        denominator.setAnswer(0);
        vm.expectRevert(abi.encodeWithSelector(IPriceOracle.InvalidRound.selector, address(denominator)));
        v.refreshPrice();
        denominator.setAnswer(1e6);
        denominator.setDecimals(8);
        vm.expectRevert(abi.encodeWithSelector(IPriceOracle.InvalidFeed.selector, address(denominator)));
        v.refreshPrice();
    }

    function testQueuedExitRequiresFreshQuoteButCanAlwaysBeCancelled() public {
        provide(5000e18);
        borrow(BORROWER, 950e18, 1e8);
        vm.prank(LP);
        v.requestRedemption(4500e18);
        vm.warp(60_601);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.processRedemption();
        vm.prank(LP);
        v.cancelRedemption();
        (,, uint256 queued) = v.redemptionQueue();
        assertEq(queued, 0);
    }

    function testChangedPriceBlocksTradingUntilAnyoneRefreshes() public {
        provide(5000e18);
        borrow(BORROWER, 950e18, 1e8);
        fund(address(this), debt, 1);
        denominator.setAnswer(2e6);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.quoteRate(1);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.supply(1);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.redeem(1);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.requestRedemption(1);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.liquidate(1);
        vm.prank(address(11));
        vm.expectRevert(IExternalMarket.ManualPriceDisabled.selector);
        v.publishPrice(2000e18);
        vm.prank(address(456));
        v.refreshPrice();
        assertEq(v.price(), 1000e18);
        assertEq(v.priceUpdatedAt(), 60_000);
    }

    function testNoArtificialFreshnessAndRecoveryWithoutOracle() public {
        provide(5000e18);
        uint256 id = borrow(BORROWER, 950e18, 1e8);
        fund(BORROWER, debt, 20e18);
        vm.warp(60_600);
        numerator.setAnswer(2050e8);
        v.refreshPrice();
        assertEq(v.priceUpdatedAt(), 60_000);
        vm.warp(60_601);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.refreshPrice();
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.quoteRate(1);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.liquidate(id);
        denominator.setOffline(true);
        vm.expectRevert("feed unavailable");
        v.refreshPrice();
        vm.startPrank(BORROWER);
        v.repay(id, 50e18);
        v.repayAll(id);
        v.withdraw(address(collateral), 1e8);
        vm.stopPrank();
        assertEq(v.activeLoanCount(), 0);
        vm.prank(LP);
        v.redeem(5000e18);
    }

    function testOlderObservationCannotReplaceCurrentPrice() public {
        numerator.setRound(2, 2200e8, 59_999, 2);
        vm.expectRevert(IMarketConfig.StalePrice.selector);
        v.refreshPrice();
        assertEq(v.price(), 2000e18);
    }

    function testFeedAndTokenMetadataRechecked() public {
        numerator.setDecimals(9);
        vm.expectRevert(abi.encodeWithSelector(IPriceOracle.InvalidFeed.selector, address(numerator)));
        v.refreshPrice();
        numerator.setDecimals(8);
        vm.mockCall(address(debt), abi.encodeWithSignature("decimals()"), abi.encode(uint8(6)));
        vm.expectRevert(abi.encodeWithSelector(IExternalMarket.AssetDecimalsChanged.selector, address(debt)));
        v.deposit(address(debt), 1);
    }

    function testRejectInvalidRoundsAndBounds() public {
        bad(0, 1000e8, 60_000, 0);
        bad(2, 0, 60_000, 2);
        bad(2, -1, 60_000, 2);
        bad(2, type(int256).max, 60_000, 2);
        bad(2, 1000e8, 60_000, 1);
        bad(2, 1000e8, 0, 2);
        bad(2, 1000e8, 60_001, 2);
        numerator.setAnswer(5001e8);
        vm.expectPartialRevert(IPriceOracle.PriceOutOfBounds.selector);
        v.refreshPrice();
        numerator.setAnswer(1);
        vm.expectPartialRevert(IPriceOracle.PriceOutOfBounds.selector);
        v.refreshPrice();
        assertEq(v.price(), 2000e18);
    }

    function bad(uint80 id, int256 answer, uint256 timestamp, uint80 answered) internal {
        numerator.setRound(id, answer, timestamp, answered);
        vm.expectRevert(abi.encodeWithSelector(IPriceOracle.InvalidRound.selector, address(numerator)));
        v.refreshPrice();
    }

    function testRefreshOfSamePricePreservesBothMinutes() public {
        provide(5000e18);
        borrow(BORROWER, 950e18, 1e8);
        v.syncPortfolio(true, 64);
        vm.warp(60_010);
        numerator.setAnswer(2000e8);
        denominator.setAnswer(1e6);
        vm.expectRevert(IExternalMarket.RefreshRequired.selector);
        v.quoteRate(1);
        v.refreshPrice();
        assertEq(v.priceUpdatedAt(), 60_010);
        (,,, bool ready) = v.portfolioStatus(false);
        (,,, bool nextReady) = v.portfolioStatus(true);
        assertTrue(ready && nextReady);
    }
}
