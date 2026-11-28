// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {Loans} from "../../src/modules/Loans.sol";

contract MarketCapacityTest is VeyraFixture {
    address internal first = address(0x10000);
    address internal applicant = address(0x11000);

    function setUp() public override {
        super.setUp();
        publish(2_000e6);
        fund(lp, usd, 2_000e6);
        vm.prank(lp);
        v.supply(2_000e6);
        for (uint256 i; i < 100; ++i) {
            address account = address(uint160(0x10000 + i));
            fund(account, eth, 1 ether);
            vm.prank(account);
            assertEq(v.openLoan(10e6, 1 ether), i + 1);
        }
        fund(applicant, eth, 1 ether);
    }

    function ensureFull() internal {
        uint256 fees = v.retained(address(usd));
        uint256 cash = v.cash();
        assertEq(v.activeLoanCount(), v.maxActiveLoans());
        vm.prank(applicant);
        vm.expectRevert(Loans.ActiveLoanLimitReached.selector);
        v.openLoan(10e6, 1 ether);
        assertEq(v.activeLoanCount(), 100);
        assertEq(v.activeLoan(applicant), 0);
        assertEq(v.available(applicant, address(eth)), 1 ether);
        assertEq(v.totalCollateral(), 100 ether);
        assertEq(v.cash(), cash);
        assertEq(v.retained(address(usd)), fees);
    }

    function useReleasedSlot() internal {
        assertEq(v.activeLoanCount(), 99);
        vm.prank(applicant);
        assertEq(v.openLoan(10e6, 1 ether), 101);
        assertEq(v.activeLoanCount(), 100);
        assertEq(v.activeLoan(first), 0);
        assertEq(v.totalCollateral(), 100 ether);
    }

    // EC-05 / INV-05, INV-12. One more opening is admitted only after a total closure.
    function testFullCapacityRevertsAndRepaymentReleasesOneSlot() public {
        ensureFull();
        fund(first, usd, 1e6);
        vm.prank(first);
        v.repay(1, 1e6);
        ensureFull();
        vm.prank(first);
        v.repayAll(1);
        useReleasedSlot();
    }

    function testLiquidationReleasesCapacityWithoutReusingClosedId() public {
        ensureFull();
        fund(liquidator, usd, 10e6);
        publish(6_300_000);
        vm.prank(liquidator);
        v.liquidate(1);
        publish(2_000e6);
        useReleasedSlot();
    }

    function testActiveIndexEnumerationMovesTheLastIdIntoTheClosedSlot() public {
        assertEq(v.activeLoanIdAt(0), 1);
        assertEq(v.activeLoanIdAt(99), 100);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", uint256(0x32)));
        v.activeLoanIdAt(100);
        fund(first, usd, 1e6);
        vm.prank(first);
        v.repayAll(1);
        assertEq(v.activeLoanIdAt(0), 100);
        assertEq(v.activeLoanIdAt(98), 99);
        vm.expectRevert(abi.encodeWithSignature("Panic(uint256)", uint256(0x32)));
        v.activeLoanIdAt(99);
        useReleasedSlot();
        assertEq(v.activeLoanIdAt(99), 101);
    }
}
