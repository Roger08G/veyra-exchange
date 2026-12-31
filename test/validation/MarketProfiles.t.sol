// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {IPriceOracle} from "../../src/interface/IPriceOracle.sol";
import {IExternalMarket} from "../../src/interface/IExternalMarket.sol";
import {Risk} from "../../src/modules/Risk.sol";
import {ExternalFixture} from "../support/ExternalFixture.sol";
import {ExampleAsset} from "../support/ExampleAsset.sol";

contract MarketProfilesTest is ExternalFixture {
    function testCannotBindFeedToTokenOrMissingContract() public {
        source.collateralFeed = address(collateral);
        invalid();
        source.collateralFeed = address(0);
        vm.expectPartialRevert(IPriceOracle.InvalidFeed.selector);
        createMarket();
        source.collateralFeed = address(numerator);
        source.minPrice = source.maxPrice;
        invalid();
    }

    function testRejectInvalidRiskProfiles() public {
        risk.marketCap++;
        invalid();
        risk.marketCap--;
        risk.loanCap++;
        invalid();
        risk.loanCap--;
        risk.maxActive++;
        invalid();
        risk.maxActive--;
        risk.maxAge = 0;
        invalid();
        risk.maxAge = 600;
        risk.reserveBps = 10_001;
        invalid();
        risk.reserveBps = 0;
        risk.maxRate++;
        invalid();
        risk.maxRate--;
        risk.baseRate = 1500;
        invalid();
        risk.baseRate = 500;
        risk.maxLtv = risk.liquidationLtv;
        invalid();
        risk.maxLtv = 5000;
        risk.liquidationLtv = 9500;
        invalid();
        risk.liquidationLtv = 7500;
        risk.kink = risk.utilizationCap;
        invalid();
    }

    function invalid() private {
        vm.expectRevert(IMarketConfig.InvalidConfiguration.selector);
        createMarket();
    }

    function testRejectWrongChainFeedAndAssetBindings() public {
        source.chainId++;
        vm.expectRevert(IPriceOracle.WrongChain.selector);
        createMarket();
        source.chainId--;
        source.debtFeed = source.collateralFeed;
        vm.expectPartialRevert(IPriceOracle.InvalidFeed.selector);
        createMarket();
        source.debtFeed = address(0);
        vm.expectPartialRevert(IPriceOracle.InvalidFeed.selector);
        createMarket();
        source.debtFeedDecimals = 0;
        source.collateralFeedDecimals = 9;
        vm.expectPartialRevert(IPriceOracle.InvalidFeed.selector);
        createMarket();
        source.collateralFeedDecimals = 8;
        pair.collateralDecimals = 6;
        invalid();
        pair.collateralDecimals = 8;
        pair.debt = address(collateral);
        invalid();
        pair.debt = address(44);
        invalid();
    }

    function testFuzzDirectFeedMatchesNativeUnits(uint8 d, uint8 c) public {
        d = uint8(bound(d, 6, 18));
        c = uint8(bound(c, 6, 18));
        debt = new ExampleAsset(d);
        collateral = new ExampleAsset(c);
        pair = IExternalMarket.Pair(address(debt), address(collateral), d, c);
        source = IPriceOracle.Source(block.chainid, address(numerator), address(0), 8, 0, 1, 5000e18);
        risk = Risk.defaults();
        risk.loanCap = uint96(1000 * 10 ** uint256(d));
        risk.marketCap = uint96(10 * uint256(risk.loanCap));
        numerator.setAnswer(2000e8 + 99);
        v = createMarket();
        assertEq(v.price(), uint256(2000e8 + 99) * 10 ** uint256(d) / 1e8);
        (uint256 subscription,,,,,) = v.parameters();
        assertEq(subscription, 10 * 10 ** uint256(d));
        provide(2 * uint256(risk.loanCap));
        borrow(BORROWER, risk.loanCap, 10 ** uint256(c));
        assertEq(v.totalCollateral(), 10 ** uint256(c));
    }

    function testFuzzCrossRateRoundsOnlyOnce(uint64 numeratorValue, uint32 denominatorValue) public {
        uint256 a = bound(numeratorValue, 1e8, 4900e8);
        uint256 b = bound(denominatorValue, 1e6, 2e6);
        numerator.setAnswer(int256(a));
        denominator.setAnswer(int256(b));
        uint256 expected = a * 1e16 / b;
        if (expected < source.minPrice) {
            vm.expectPartialRevert(IPriceOracle.PriceOutOfBounds.selector);
            v.refreshPrice();
        } else {
            v.refreshPrice();
            assertEq(v.price(), expected);
        }
    }
}
