// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ExternalFixture} from "../support/ExternalFixture.sol";

contract ExternalGasTest is ExternalFixture {
    function setUp() public override {
        super.setUp();
        provide(1_250_000e18);
        for (uint256 i; i < 64; ++i) {
            borrow(address(uint160(500 + i)), 15_000e18, 15e8);
        }
        numerator.setAnswer(500e8);
        v.refreshPrice();
    }

    function testWideImpairedBatch() public {
        vm.cool(address(v));
        v.syncPortfolio(false, 64);
        uint256 used = vm.lastFrameGas().gasTotalUsed;
        emit log_named_uint("wideImpaired64", used);
        assertLe(used, 4_000_000);
    }

    function testCrossFeedRefresh() public {
        numerator.setAnswer(1000e8);
        vm.cool(address(v));
        vm.cool(address(numerator));
        vm.cool(address(denominator));
        vm.cool(v.oracle());
        v.refreshPrice();
        uint256 used = vm.lastFrameGas().gasTotalUsed;
        emit log_named_uint("refreshPrice", used);
        assertLe(used, 130_000);
    }
}
