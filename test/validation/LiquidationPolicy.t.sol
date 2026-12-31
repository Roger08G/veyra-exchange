// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {IRiskEngine} from "../../src/interface/IRiskEngine.sol";
import {Loans} from "../../src/modules/Loans.sol";

contract LiquidationPolicyTest is VeyraFixture {
    function setUp() public override {
        super.setUp();
        fund(lp, usd, 20_000e6);
        vm.prank(lp);
        v.supply(20_000e6);
        fund(borrower, eth, 1 ether);
        fund(liquidator, usd, 10_000e6);
        publish(20_000e6);
    }

    function open(uint256 debt) private returns (uint256) {
        vm.prank(borrower);
        return v.openLoan(debt, 1 ether);
    }

    // EC-05 / INV-08 and EC-07 / CL-27..33. Independent integer model, including rounding at the split.
    function testFuzzPreviewMatchesFundsAndResidualHealth(uint64 amount, uint64 value) public {
        uint256 debt = bound(amount, 1, 10_000e6);
        uint256 price = bound(value, 1, debt * 2);
        uint256 id = open(debt);
        publish(price);
        IRiskEngine.Assessment memory q = v.riskEngine().preview(id);
        assertEq(q.debt, debt);
        assertEq(q.healthBps, price * 7500 / debt);
        assertEq(q.minimumSafePrice, (debt * 4 + 2) / 3);
        if (debt * 4 <= price * 3) {
            assertEq(q.repaid, 0);
            vm.prank(liquidator);
            vm.expectRevert(Loans.NotLiquidatable.selector);
            v.liquidate(id);
            return;
        }
        uint256 award = (debt / 2 * 1.05 ether + price - 1) / price;
        bool split = debt >= 2e6 && award < 1 ether && (debt - debt / 2) * 4 ether <= (1 ether - award) * price * 3;
        assertEq(q.remainingDebt, split ? debt - debt / 2 : 0);
        uint256 equity = v.equity();
        vm.prank(liquidator);
        v.liquidateBounded(id, q.repaid, q.seized, block.timestamp);
        assertEq(v.equity(), equity);
        assertEq(v.available(liquidator, address(usd)), 10_000e6 - q.repaid);
        assertEq(v.available(liquidator, address(eth)), q.seized);
        assertEq(v.available(borrower, address(eth)), q.returnedCollateral);
        assertEq(q.seized + q.returnedCollateral + v.totalCollateral(), 1 ether);
        assertEq(q.repaid + q.remainingDebt + q.badDebt, debt);
        assertEq(v.loan(id).debt, q.remainingDebt);
        if (split) {
            assertEq(q.seized, award);
            assertGe(v.riskEngine().preview(id).healthBps, 10_000);
            assertEq(q.badDebt, 0);
            assertEq(v.activeLoanCount(), 1);
        } else {
            assertEq(v.activeLoanCount(), 0);
            assertEq(q.repaid, _recovery(debt, price));
        }
    }

    function _recovery(uint256 debt, uint256 price) private pure returns (uint256) {
        uint256 amount = (price * 100 + 104) / 105;
        return debt < amount ? debt : amount;
    }

    function testBelowTwoTokensRequiresFullSettlement() public {
        uint256 id = open(2e6 - 1);
        publish(2.5e6);
        IRiskEngine.Assessment memory q = v.riskEngine().preview(id);
        assertEq(q.remainingDebt, 0);
        assertEq(q.repaid, 2e6 - 1);
        assertGt(q.returnedCollateral, 0);
    }

    function testExactlyTwoTokensMayLeaveOneToken() public {
        uint256 id = open(2e6);
        publish(2.5e6);
        IRiskEngine.Assessment memory q = v.riskEngine().preview(id);
        assertEq(q.remainingDebt, 1e6);
        assertEq(q.repaid, 1e6);
    }

    function testWidePriceSaturatesDisplayWithoutChangingEligibility() public {
        uint256 id = open(1);
        publish(type(uint256).max);
        IRiskEngine.Assessment memory q = v.riskEngine().preview(id);
        assertEq(q.healthBps, 1_000_000_000);
        assertEq(q.requiredCollateral, 1);
        assertEq(q.repaid, 0);
        vm.prank(borrower);
        v.removeCollateral(id, 1 ether - 1);
        assertEq(v.totalCollateral(), 1);
    }
}
