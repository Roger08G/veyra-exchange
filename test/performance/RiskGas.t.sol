// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ExternalFixture} from "../support/ExternalFixture.sol";
import {IRiskEngine} from "../../src/interface/IRiskEngine.sol";

contract RiskGasTest is ExternalFixture {
    IRiskEngine private engine;

    function setUp() public override {
        super.setUp();
        provide(5000e18);
        borrow(BORROWER, 800e18, 1e8);
        fund(BORROWER, collateral, 1e8);
        fund(LIQUIDATOR, debt, 2000e18);
        numerator.setAnswer(1100e8);
        v.refreshPrice();
        v.syncPortfolio(false, 64);
        v.syncPortfolio(true, 64);
        engine = v.riskEngine();
    }

    function measure(string memory label, uint256 budget) private {
        uint256 used = vm.lastFrameGas().gasTotalUsed;
        emit log_named_uint(label, used);
        assertLe(used, budget);
    }

    function testGasRiskPreview() public {
        engine.preview(1);
        measure("riskPreview", 180_000);
    }

    function testGasBoundedPartialBothWindows() public {
        vm.prank(LIQUIDATOR);
        v.liquidateBounded(1, 400e18, 40_000_000, block.timestamp);
        measure("boundedPartial", 900_000);
    }

    function testGasRescueBothWindows() public {
        vm.prank(BORROWER);
        v.addCollateral(1, 1e8);
        measure("rescue", 600_000);
    }
}
