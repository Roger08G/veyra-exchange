// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccountsCaseBase} from "./AccountsCaseBase.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {ExactTransfer} from "../../src/security/ExactTransfer.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {ITreasury} from "../../src/interface/ITreasury.sol";
import {IAccounts} from "../../src/interface/IAccounts.sol";
import {IPayments} from "../../src/interface/IPayments.sol";
import {IPlans} from "../../src/interface/IPlans.sol";
import {IERC20} from "../../src/interface/IERC20.sol";
import {Vm} from "forge-std/Vm.sol";
import {MockToken} from "../../src/tokens/MockToken.sol";
import {Veyra} from "../../src/core/Veyra.sol";

/// @dev Models an enclosing transaction that cancels after a successful protocol operation.
contract CancelledTransaction {
    error CancelledAfterSuccess();

    function executeThenCancel(address target, bytes calldata data) external {
        (bool ok,) = target.call(data);
        require(ok, "protocol operation failed before outer cancellation");
        revert CancelledAfterSuccess();
    }
}

contract RevenueCasesTest is AccountsCaseBase {
    function testIncomeInOneInstanceCannotBeDrawnFromAnother() public {
        Veyra other = new Veyra(address(usd), address(eth), admin, oracle, guardian, treasury);
        fund(borrower, usd, 10e6);
        vm.prank(borrower);
        v.subscribe();
        usd.mint(lp, 10e6);
        vm.prank(lp);
        usd.transfer(address(other), 10e6);
        vm.prank(treasury);
        vm.expectRevert(abi.encodeWithSelector(Accounts.InsufficientRevenue.selector, address(usd)));
        other.withdrawRevenue(address(usd), 1);
        assertEq(v.retained(address(usd)), 10e6);
        assertEq(other.retained(address(usd)), 0);
        assertEq(usd.balanceOf(address(v)), 10e6);
        assertEq(usd.balanceOf(address(other)), 10e6);
        assertEq(usd.balanceOf(treasury), 0);
    }

    function testPreparedRetainedDisagreesWithRecordedOriginAndCannotCreateBacking() public {
        fund(borrower, usd, 10e6);
        vm.recordLogs();
        vm.prank(borrower);
        v.subscribe();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        assertEq(logs.length, 1);
        assertEq(logs[0].topics[0], IPlans.PlanPurchased.selector);
        (uint256 fee,,,) = abi.decode(logs[0].data, (uint256, uint256, uint256, bool));
        setRetained(usd, fee + 1);
        assertEq(v.retained(address(usd)), fee + 1);
        assertLt(usd.balanceOf(address(v)), v.retained(address(usd)));
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 1)),
            abi.encodeWithSelector(ExactTransfer.InsufficientBacking.selector, address(usd), fee - 1, fee)
        );
    }

    function testConfirmedOriginLogsReconcileGrossHistoryWithPartialThenFullWithdrawal() public {
        fund(borrower, usd, 20e6);
        fund(borrower, eth, 2_000);
        assertEq(v.retained(address(usd)), 0);
        assertEq(v.retained(address(eth)), 0);
        vm.recordLogs();
        vm.startPrank(borrower);
        v.pay(lp, 501);
        v.pay(lp, 501);
        v.pay(lp, 1);
        v.withdraw(address(eth), 2_000);
        v.subscribe();
        vm.stopPrank();
        vm.startPrank(treasury);
        v.withdrawRevenue(address(usd), 10e6 + 1);
        assertEq(v.retained(address(usd)), 1);
        v.withdrawRevenue(address(usd), 1);
        v.withdrawRevenue(address(eth), 2);
        vm.stopPrank();
        Vm.Log[] memory logs = vm.getRecordedLogs();
        uint256[2] memory gross;
        uint256[2] memory removed;
        uint256 economicEvents;
        for (uint256 i; i < logs.length; ++i) {
            Vm.Log memory entry = logs[i];
            if (entry.emitter != address(v)) continue;
            ++economicEvents;
            bytes32 signature = entry.topics[0];
            if (signature == IPayments.Payment.selector) {
                assertEq(entry.topics[3], bytes32(uint256(uint160(address(usd)))));
                (uint256 amount, uint256 net, uint256 fee,) = abi.decode(entry.data, (uint256, uint256, uint256, bool));
                assertEq(amount, net + fee);
                gross[0] += fee;
            } else if (signature == IPlans.PlanPurchased.selector) {
                assertEq(entry.topics[2], bytes32(uint256(uint160(address(usd)))));
                (uint256 fee,,,) = abi.decode(entry.data, (uint256, uint256, uint256, bool));
                gross[0] += fee;
            } else if (signature == IAccounts.Withdrawn.selector) {
                assertEq(entry.topics[2], bytes32(uint256(uint160(address(eth)))));
                (uint256 amount, uint256 net, uint256 fee,) = abi.decode(entry.data, (uint256, uint256, uint256, bool));
                assertEq(amount, net + fee);
                gross[1] += fee;
            } else {
                assertEq(signature, ITreasury.RevenueWithdrawn.selector);
                assertEq(entry.topics[1], bytes32(uint256(uint160(treasury))));
                uint256 t = entry.topics[2] == bytes32(uint256(uint160(address(usd)))) ? 0 : 1;
                removed[t] += abi.decode(entry.data, (uint256));
            }
        }
        assertEq(economicEvents, 8);
        assertEq(gross[0], 10e6 + 2);
        assertEq(gross[1], 2);
        assertEq(removed[0], usd.balanceOf(treasury));
        assertEq(removed[1], eth.balanceOf(treasury));
        assertEq(v.retained(address(usd)), gross[0] - removed[0]);
        assertEq(v.retained(address(eth)), gross[1] - removed[1]);
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 1)),
            abi.encodeWithSelector(Accounts.InsufficientRevenue.selector, address(usd))
        );
    }

    function testUnsupportedRevenueAndRetainedOnlyTokenCannotBeDisabled() public {
        fund(borrower, usd, 10e6);
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 1)),
            abi.encodeWithSelector(Accounts.InsufficientRevenue.selector, address(usd))
        );
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 0)),
            abi.encodeWithSelector(Accounts.ZeroAmount.selector)
        );
        vm.prank(borrower);
        v.subscribe();
        assertEq(usd.balanceOf(address(v)), 10e6);
        assertEq(v.totalAvailable(address(usd)), 0);
        assertEq(v.retained(address(usd)), 10e6);
        rejected(
            admin,
            abi.encodeCall(v.setEnabled, (address(usd), false)),
            abi.encodeWithSelector(IMarketConfig.OutstandingObligations.selector, address(usd))
        );
        rejected(
            borrower,
            abi.encodeCall(v.withdraw, (address(usd), 1)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd))
        );
        address unknown = makeAddr("unknown");
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (unknown, 1)),
            abi.encodeWithSelector(IMarketConfig.AssetDisabled.selector, unknown)
        );
        rejected(treasury, abi.encodeWithSignature("withdrawRevenue(address,address,uint256)", address(usd), lp, 1), "");
        rejected(admin, abi.encodeWithSignature("setTreasury(address)", lp), "");
        rejected(admin, abi.encodeWithSignature("collectRevenue(address,uint256)", address(usd), 1), "");
        rejected(treasury, abi.encodeWithSignature("refundRevenue(address,uint256)", address(usd), 1), "");
        rejected(treasury, abi.encodeWithSignature("migrateRevenue(address)", lp), "");
        vm.prank(treasury);
        v.withdrawRevenue(address(usd), 10e6);
        rejected(treasury, abi.encodeWithSignature("adjustRevenue(address,int256)", address(usd), int256(-1)), "");
        assertEq(usd.balanceOf(treasury), 10e6);
    }

    function testActiveLoanAndPoolReturnStaySeparateFromRevenueWithdrawals() public {
        uint256 id = seedLoan();
        fund(borrower, usd, 100e6);
        uint256 opening = v.retained(address(usd));
        assertEq(opening, 8e6);
        assertEq(v.reserve(), 2e6);
        vm.warp(block.timestamp + 365 days);
        assertEq(v.loan(id).interest, 80e6);
        assertEq(v.retained(address(usd)), opening);
        bytes32 loan = keccak256(abi.encode(v.loan(id)));
        uint256 held = usd.balanceOf(address(v));
        vm.prank(treasury);
        v.withdrawRevenue(address(usd), opening);
        assertEq(v.retained(address(usd)), 0);
        assertEq(usd.balanceOf(address(v)), held - opening);
        assertEq(v.available(borrower, address(usd)), 1_090e6);
        assertEq(v.sharesOf(lp), 2_000e6);
        assertEq(v.cash(), 1_000e6);
        assertEq(keccak256(abi.encode(v.loan(id))), loan);
        vm.prank(borrower);
        v.repayAll(id);
        assertEq(v.cash(), 2_080e6);
        assertEq(v.retained(address(usd)), 0);
    }

    function testInsufficientTreasuryBackingAndTokenFailureRestoreRetainedIncome() public {
        fund(borrower, usd, 11e6);
        vm.prank(borrower);
        v.subscribe();
        deal(address(usd), address(v), 11e6 - 1);
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 1)),
            abi.encodeWithSelector(ExactTransfer.InsufficientBacking.selector, address(usd), 11e6 - 2, 11e6 - 1)
        );
        deal(address(usd), address(v), 10e6 - 1);
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 10e6)),
            abi.encodeWithSelector(MockToken.InsufficientBalance.selector, address(v))
        );
        deal(address(usd), address(v), 11e6);
        bytes memory callData = abi.encodeCall(IERC20.transfer, (treasury, 100));
        vm.mockCall(address(usd), callData, abi.encode(false));
        rejected(
            treasury,
            abi.encodeCall(v.withdrawRevenue, (address(usd), 100)),
            abi.encodeWithSelector(ExactTransfer.TransferFailed.selector, address(usd))
        );
        vm.clearMockedCalls();
        bytes memory reason = abi.encodeWithSelector(MockToken.InsufficientBalance.selector, address(v));
        vm.mockCallRevert(address(usd), callData, reason);
        rejected(treasury, abi.encodeCall(v.withdrawRevenue, (address(usd), 100)), reason);
        vm.clearMockedCalls();
    }

    function testOuterCancellationRollsBackSuccessfulPaymentPlanAndRevenueTransfer() public {
        fund(borrower, usd, 30e6);
        address withCode = address(new CancelledTransaction());
        vm.etch(borrower, withCode.code);
        vm.etch(treasury, withCode.code);
        bytes32 before = stateDigest();
        vm.expectRevert(CancelledTransaction.CancelledAfterSuccess.selector);
        CancelledTransaction(borrower).executeThenCancel(address(v), abi.encodeCall(v.pay, (lp, 1e6)));
        assertEq(stateDigest(), before);
        vm.expectRevert(CancelledTransaction.CancelledAfterSuccess.selector);
        CancelledTransaction(borrower).executeThenCancel(address(v), abi.encodeCall(v.subscribe, ()));
        assertEq(stateDigest(), before);
        vm.prank(borrower);
        v.subscribe();
        before = stateDigest();
        vm.expectRevert(CancelledTransaction.CancelledAfterSuccess.selector);
        CancelledTransaction(treasury)
            .executeThenCancel(address(v), abi.encodeCall(v.withdrawRevenue, (address(usd), 10e6)));
        assertEq(stateDigest(), before);
    }
}
