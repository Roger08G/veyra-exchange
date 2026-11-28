// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccountsCaseBase} from "./AccountsCaseBase.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {IPlans} from "../../src/interface/IPlans.sol";
import {IPayments} from "../../src/interface/IPayments.sol";
import {Vm} from "forge-std/Vm.sol";
import {stdError} from "forge-std/StdError.sol";
import {stdStorage, StdStorage} from "forge-std/StdStorage.sol";

contract PaymentPlanCasesTest is AccountsCaseBase {
    using stdStorage for StdStorage;

    function testFuzzConfiguredFeeBoundsForBothPlans(uint256 gross) public view {
        gross = bound(gross, 1, type(uint256).max);
        for (uint256 i; i < 2; ++i) {
            bool paid = i != 0;
            (uint256 withdrawal, uint256 payment, uint256 opening, uint256 annual) = v.planTerms(paid);
            assertEq(withdrawal, paid ? 5 : 10);
            assertEq(payment, paid ? 5 : 20);
            assertEq(opening, paid ? 50 : 100);
            assertEq(annual, paid ? 500 : 800);
            assertEq(Accounts.fee(gross, withdrawal), gross / (paid ? 2_000 : 1_000));
            assertEq(Accounts.fee(gross, payment), gross / (paid ? 2_000 : 500));
            assertLt(Accounts.fee(gross, withdrawal), gross);
            assertLt(Accounts.fee(gross, payment), gross);
        }
    }

    function testPreparedUnpaidPeriodIsDetectableAgainstTheEmptyFeeHistory() public {
        uint256 future = block.timestamp + 30 days;
        stdstore.target(address(v)).sig(v.plan.selector).with_key(borrower).depth(1).checked_write(future);
        (bool paid, uint256 end) = v.plan(borrower);
        assertTrue(paid);
        assertEq(end, future);
        assertEq(v.retained(address(usd)), 0);
        assertEq(usd.balanceOf(address(v)), 0);
        assertEq(v.available(borrower, address(usd)), 0);
        rejected(
            borrower,
            abi.encodeCall(v.renew, ()),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd))
        );
    }

    function testEqualPaymentsHaveDistinctEventsAndIsolateThirdPartyAndSurplus() public {
        uint256 id = seedLoan();
        uint256 previousRevenue = v.retained(address(usd));
        bytes32 previousLoan = keccak256(abi.encode(v.loan(id)));
        fund(liquidator, usd, 2_001);
        fund(liquidator, eth, 11);
        fund(lp, eth, 12);
        usd.mint(lp, 2);
        vm.prank(lp);
        usd.transfer(address(v), 2);
        uint256 custody = usd.balanceOf(address(v));
        uint256 borrowerBalance = v.available(borrower, address(usd));
        uint256 previousShares = v.sharesOf(lp);
        vm.recordLogs();
        vm.startPrank(liquidator);
        assertEq(v.pay(lp, 1_000), 998);
        assertEq(v.pay(lp, 1_000), 998);
        vm.stopPrank();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 2);
        for (uint256 i; i < 2; ++i) {
            assertEq(logs[i].emitter, address(v));
            assertEq(logs[i].topics[0], IPayments.Payment.selector);
            assertEq(logs[i].topics[1], bytes32(uint256(uint160(liquidator))));
            assertEq(logs[i].topics[2], bytes32(uint256(uint160(lp))));
            assertEq(logs[i].topics[3], bytes32(uint256(uint160(address(usd)))));
            assertEq(logs[i].data, abi.encode(uint256(1_000), uint256(998), uint256(2), false));
        }
        assertEq(v.available(lp, address(usd)), 1_996);
        assertEq(v.available(liquidator, address(usd)), 1);
        assertEq(v.available(borrower, address(usd)), borrowerBalance);
        assertEq(v.available(liquidator, address(eth)), 11);
        assertEq(v.available(lp, address(eth)), 12);
        assertEq(v.sharesOf(lp), previousShares);
        assertEq(keccak256(abi.encode(v.loan(id))), previousLoan);
        assertEq(usd.balanceOf(address(v)), custody);
        assertEq(v.retained(address(usd)), previousRevenue + 4);
        rejected(
            liquidator,
            abi.encodeCall(v.pay, (lp, 2)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, liquidator, address(usd))
        );
        vm.prank(liquidator);
        assertEq(v.pay(lp, 1), 1);
        rejected(
            liquidator,
            abi.encodeCall(v.pay, (lp, 1)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, liquidator, address(usd))
        );
    }

    function testPaymentRoundingForSplitAmountsAndUint256Maximum() public {
        fund(lp, usd, type(uint256).max);
        vm.prank(lp);
        uint256 net = v.pay(borrower, type(uint256).max);
        uint256 fee = type(uint256).max / 500;
        assertEq(net, type(uint256).max - fee);
        assertEq(v.retained(address(usd)), fee);
        vm.startPrank(borrower);
        assertEq(v.pay(liquidator, 499), 499);
        assertEq(v.pay(liquidator, 2), 2);
        assertEq(v.pay(liquidator, 501), 500);
        vm.stopPrank();
        assertEq(v.available(liquidator, address(usd)), 1_001);
        assertEq(v.retained(address(usd)), fee + 1);
    }

    function testPostDebitOverflowRevertsBothRecipientCreditAndRevenueRecognition() public {
        fund(borrower, usd, 1_000);
        setAvailable(lp, usd, type(uint256).max);
        rejected(borrower, abi.encodeCall(v.pay, (lp, 1_000)), stdError.arithmeticError);
        setAvailable(lp, usd, 0);
        setRetained(usd, type(uint256).max);
        rejected(borrower, abi.encodeCall(v.pay, (lp, 1_000)), stdError.arithmeticError);
        setRetained(usd, type(uint256).max - 2);
        vm.prank(borrower);
        v.pay(lp, 1_000);
        assertEq(v.retained(address(usd)), type(uint256).max);
    }

    function testUnsupportedPaymentEntrypointsRevertWithNoLedgerEffects() public {
        fund(lp, usd, 1_000);
        address[] memory recipients = new address[](2);
        uint256[] memory amounts = new uint256[](2);
        recipients[0] = lp;
        recipients[1] = lp;
        amounts[0] = 600;
        amounts[1] = 600;
        rejected(admin, abi.encodeWithSignature("payFrom(address,address,uint256)", lp, borrower, 100), "");
        rejected(lp, abi.encodeWithSignature("pay(address,address,uint256)", address(eth), borrower, 1), "");
        rejected(lp, abi.encodeWithSignature("pay(address,address,uint256)", makeAddr("unlisted"), borrower, 1), "");
        rejected(lp, abi.encodeWithSignature("payBatch(address[],uint256[])", new address[](0), new uint256[](0)), "");
        rejected(lp, abi.encodeWithSignature("payBatch(address[],uint256[])", recipients, amounts), "");
        rejected(lp, abi.encodeWithSignature("multicall(bytes[])", new bytes[](0)), "");
    }

    function testPlanUsesOnlyOwnersUsdAndLeavesLoanSharesAndCollateralUntouched() public {
        uint256 id = seedLoan();
        bytes32 debt = keccak256(abi.encode(v.loan(id)));
        vm.prank(borrower);
        v.pay(liquidator, 990e6);
        fund(borrower, eth, 10 ether);
        fund(borrower, usd, 10e6 - 1);
        rejected(
            borrower,
            abi.encodeCall(v.subscribe, ()),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd))
        );
        rejected(
            lp,
            abi.encodeCall(v.pay, (liquidator, 1)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, lp, address(usd))
        );
        rejected(
            lp,
            abi.encodeCall(v.subscribe, ()),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, lp, address(usd))
        );
        fund(borrower, usd, 1);
        vm.prank(borrower);
        v.subscribe();
        assertEq(v.available(borrower, address(usd)), 0);
        assertEq(v.available(borrower, address(eth)), 10 ether);
        assertEq(v.sharesOf(lp), 2_000e6);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(keccak256(abi.encode(v.loan(id))), debt);
    }

    function testExpiryBoundaryIndependentHistoriesAndIdentifiableRenewals() public {
        uint256 t = 1_710_000_000;
        vm.warp(t);
        fund(lp, usd, 30e6);
        fund(borrower, usd, 20e6);
        (bool initial, uint256 exact) = v.plan(borrower);
        assertFalse(initial);
        assertEq(exact, 0);
        vm.prank(lp);
        v.subscribe();
        vm.prank(borrower);
        v.subscribe();
        vm.startPrank(lp);
        vm.recordLogs();
        v.renew();
        v.renew();
        vm.stopPrank();
        Vm.Log[] memory records = vm.getRecordedLogs();
        assertEq(records.length, 2);
        for (uint256 i; i < 2; ++i) {
            assertEq(records[i].emitter, address(v));
            assertEq(records[i].topics[0], IPlans.PlanPurchased.selector);
            assertEq(records[i].topics[1], bytes32(uint256(uint160(lp))));
            assertEq(records[i].topics[2], bytes32(uint256(uint160(address(usd)))));
            assertEq(records[i].data, abi.encode(uint256(10e6), t + (i + 1) * 30 days, t + (i + 2) * 30 days, true));
        }
        vm.warp(t + 30 days - 1);
        (bool before,) = v.plan(borrower);
        assertTrue(before);
        vm.warp(t + 30 days);
        (bool paidAtExpiry, uint256 borrowerExpiry) = v.plan(borrower);
        assertFalse(paidAtExpiry);
        assertEq(borrowerExpiry, t + 30 days);
        (bool active, uint256 lpExpiry) = v.plan(lp);
        assertTrue(active);
        assertEq(lpExpiry, t + 90 days);
        vm.warp(t + 30 days + 1);
        (bool afterExpiry,) = v.plan(borrower);
        assertFalse(afterExpiry);
        assertEq(v.retained(address(usd)), 40e6);
        vm.warp(t + 90 days);
        rejected(
            lp,
            abi.encodeCall(v.renew, ()),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, lp, address(usd))
        );
        vm.prank(borrower);
        assertEq(v.renew(), t + 120 days);
        assertEq(v.retained(address(usd)), 50e6);
    }

    function testExactExpiryRenewalAndCheckedLimitOfPeriodAndFee() public {
        fund(borrower, usd, 30e6);
        vm.prank(borrower);
        uint256 expiry = v.subscribe();
        vm.warp(expiry);
        vm.prank(borrower);
        assertEq(v.renew(), expiry + 30 days);
        setRetained(usd, type(uint256).max - 10e6 + 1);
        rejected(borrower, abi.encodeCall(v.renew, ()), stdError.arithmeticError);
        setRetained(usd, type(uint256).max - 10e6);
        vm.prank(borrower);
        v.renew();
        assertEq(v.retained(address(usd)), type(uint256).max);
        vm.warp(type(uint256).max - 30 days + 1);
        rejected(borrower, abi.encodeCall(v.subscribe, ()), stdError.arithmeticError);
    }

    function testNoAlternativeFundingPlanParametersOrCancellation() public {
        fund(borrower, usd, 30e6);
        vm.prank(borrower);
        v.subscribe();
        rejected(admin, abi.encodeWithSignature("subscribeFor(address)", borrower), "");
        rejected(admin, abi.encodeWithSignature("renewFor(address)", borrower), "");
        rejected(
            admin, abi.encodeWithSignature("setPlanTerms(bool,uint256,uint256,uint256,uint256)", true, 0, 0, 0, 0), ""
        );
        rejected(borrower, abi.encodeWithSignature("subscribe(uint8)", uint8(2)), "");
        rejected(borrower, abi.encodeWithSignature("subscribe(address,uint256)", address(eth), 10 ether), "");
        rejected(borrower, abi.encodeWithSignature("cancelPlan()"), "");
        rejected(borrower, abi.encodeWithSignature("refundSubscription()"), "");
        (uint256 price, uint256 duration,,,,) = v.parameters();
        assertEq(price, 10e6);
        assertEq(duration, 30 days);
    }
}
