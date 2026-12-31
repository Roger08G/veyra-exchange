// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {ConfiguredVeyra} from "../../src/core/ConfiguredVeyra.sol";
import {IPriceOracle} from "../../src/interface/IPriceOracle.sol";
import {IExternalMarket} from "../../src/interface/IExternalMarket.sol";
import {Risk} from "../../src/modules/Risk.sol";
import {ExampleAsset} from "./ExampleAsset.sol";
import {ExampleFeed} from "./ExampleFeed.sol";

abstract contract ExternalFixture is Test {
    ConfiguredVeyra internal v;
    ExampleAsset internal debt;
    ExampleAsset internal collateral;
    ExampleFeed internal numerator;
    ExampleFeed internal denominator;
    IExternalMarket.Pair internal pair;
    IPriceOracle.Source internal source;
    Risk.Settings internal risk;
    address internal constant LP = address(101);
    address internal constant BORROWER = address(102);
    address internal constant LIQUIDATOR = address(103);

    function setUp() public virtual {
        vm.warp(60_000);
        debt = new ExampleAsset(18);
        collateral = new ExampleAsset(8);
        numerator = new ExampleFeed(8, 2_000e8);
        denominator = new ExampleFeed(6, 1e6);
        pair = IExternalMarket.Pair(address(debt), address(collateral), 18, 8);
        source = IPriceOracle.Source(block.chainid, address(numerator), address(denominator), 8, 6, 1e18, 5000e18);
        risk = Risk.Settings(100_000e18, 1_000_000e18, 8500, 5000, 700, 1400, 3000, 1000, 5000, 7000, 1000, 600);
        v = createMarket();
    }

    function createMarket() internal returns (ConfiguredVeyra) {
        return new ConfiguredVeyra(pair, address(11), address(12), address(13), risk, source);
    }

    function fund(address who, ExampleAsset asset, uint256 amount) internal {
        asset.mint(who, amount);
        vm.startPrank(who);
        asset.approve(address(v), amount);
        v.deposit(address(asset), amount);
        vm.stopPrank();
    }

    function provide(uint256 amount) internal {
        fund(LP, debt, amount);
        vm.prank(LP);
        v.supply(amount);
    }

    function borrow(address who, uint256 amount, uint256 locked) internal returns (uint256) {
        fund(who, collateral, locked);
        vm.prank(who);
        return v.openLoan(amount, locked);
    }
}
