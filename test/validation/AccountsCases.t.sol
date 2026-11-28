// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {AccountsCaseBase} from "./AccountsCaseBase.sol";
import {IERC20} from "../../src/interface/IERC20.sol";
import {IMarketConfig} from "../../src/interface/IMarketConfig.sol";
import {Accounts} from "../../src/modules/Accounts.sol";
import {ExactTransfer} from "../../src/security/ExactTransfer.sol";
import {MockToken} from "../../src/tokens/MockToken.sol";
import {MockUSD} from "../../src/tokens/MockUSD.sol";
import {stdError} from "forge-std/StdError.sol";

contract CustodyCasesTest is AccountsCaseBase {
    function testZeroThenExactAllowanceAndWalletForEachAsset() public {
        IERC20[2] memory assets = [IERC20(address(usd)), IERC20(address(eth))];
        for (uint256 i; i < 2; ++i) {
            IERC20 asset = assets[i];
            address token = address(asset);
            assertEq(asset.balanceOf(address(v)), 0);
            assertEq(v.totalAvailable(token), 0);
            assertEq(v.retained(token), 0);
            rejected(
                borrower, abi.encodeCall(v.withdraw, (token, 0)), abi.encodeWithSelector(Accounts.ZeroAmount.selector)
            );
            rejected(
                borrower, abi.encodeCall(v.deposit, (token, 0)), abi.encodeWithSelector(Accounts.ZeroAmount.selector)
            );
            rejected(
                borrower,
                abi.encodeCall(v.withdraw, (token, 1)),
                abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, token)
            );
            MockToken(token).mint(borrower, 1);
            vm.prank(borrower);
            asset.approve(address(v), 1);
            rejected(
                borrower,
                abi.encodeCall(v.deposit, (token, 2)),
                abi.encodeWithSelector(MockToken.InsufficientAllowance.selector, borrower, address(v))
            );
            vm.prank(borrower);
            asset.approve(address(v), 2);
            rejected(
                borrower,
                abi.encodeCall(v.deposit, (token, 2)),
                abi.encodeWithSelector(MockToken.InsufficientBalance.selector, borrower)
            );
            MockToken(token).mint(borrower, 1);
            vm.prank(borrower);
            v.deposit(token, 2);
            assertEq(asset.allowance(borrower, address(v)), 0);
            assertEq(v.available(borrower, token), 2);
            assertEq(v.totalAvailable(token), 2);
            assertEq(asset.balanceOf(borrower), 0);
            rejected(
                borrower,
                abi.encodeCall(v.withdraw, (token, 3)),
                abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, token)
            );
            vm.startPrank(borrower);
            assertEq(v.withdraw(token, 1), 1);
            assertEq(v.withdraw(token, 1), 1);
            vm.stopPrank();
            assertEq(v.totalAvailable(token), 0);
            assertEq(v.retained(token), 0);
            assertEq(asset.balanceOf(borrower), 2);
        }
    }

    function testRepeatedDepositsAndDonationsStaySeparatedByWalletAndToken() public {
        MockUSD copy = new MockUSD(address(this));
        copy.mint(borrower, 2);
        vm.prank(borrower);
        copy.transfer(address(v), 2);
        assertFalse(v.enabled(address(copy)));
        rejected(
            borrower,
            abi.encodeCall(v.deposit, (address(copy), 1)),
            abi.encodeWithSelector(IMarketConfig.AssetDisabled.selector, address(copy))
        );
        assertEq(v.available(borrower, address(copy)), 0);
        IERC20[2] memory assets = [IERC20(address(usd)), IERC20(address(eth))];
        for (uint256 t; t < 2; ++t) {
            IERC20 asset = assets[t];
            address token = address(asset);
            MockToken(token).mint(borrower, 3);
            vm.prank(borrower);
            asset.transfer(address(v), 1);
            assertEq(asset.balanceOf(address(v)), 1);
            assertEq(v.totalAvailable(token), 0);
            fund(borrower, asset, 1_000);
            vm.prank(borrower);
            assertEq(v.withdraw(token, 1_000), 999);
            assertEq(v.retained(token), 1);
            fund(lp, asset, 3);
            fund(lp, asset, 7);
            vm.prank(borrower);
            asset.transfer(address(v), 2);
            fund(borrower, asset, 11);
            assertEq(asset.balanceOf(address(v)), 25);
            assertEq(v.available(lp, token), 10);
            assertEq(v.available(borrower, token), 11);
            assertEq(v.totalAvailable(token), 21);
            assertEq(v.retained(token), 1);
            rejected(
                admin,
                abi.encodeCall(v.withdraw, (token, 1)),
                abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, admin, token)
            );
        }
    }

    function testInexactDepositRejectsZeroLessOrMoreWithoutChangingAllowanceOrBalances() public {
        usd.mint(borrower, 10);
        vm.prank(borrower);
        usd.approve(address(v), 10);
        uint256[3] memory reported = [uint256(0), 9, 11];
        bytes32 before = stateDigest();
        for (uint256 i; i < 3; ++i) {
            bytes[] memory samples = new bytes[](2);
            samples[0] = abi.encode(uint256(0));
            samples[1] = abi.encode(reported[i]);
            vm.mockCalls(address(usd), abi.encodeCall(IERC20.balanceOf, (address(v))), samples);
            vm.prank(borrower);
            vm.expectRevert(abi.encodeWithSelector(ExactTransfer.InexactTransfer.selector, address(usd)));
            v.deposit(address(usd), 10);
            vm.clearMockedCalls();
            assertEq(stateDigest(), before);
        }
    }

    function testMaxDepositFitsThenOverflowInEitherBucketRollsBackTransfer() public {
        uint256 max = type(uint256).max;
        fund(borrower, usd, max - 1);
        fund(borrower, usd, 1);
        assertEq(v.totalAvailable(address(usd)), max);
        assertEq(v.available(borrower, address(usd)), max);
        eth.mint(lp, 1);
        vm.prank(lp);
        eth.approve(address(v), 1);
        setTotal(eth, max);
        rejected(lp, abi.encodeCall(v.deposit, (address(eth), 1)), stdError.arithmeticError);
        setTotal(eth, 0);
        setAvailable(lp, eth, max);
        rejected(lp, abi.encodeCall(v.deposit, (address(eth), 1)), stdError.arithmeticError);
    }

    function testInconsistentTotalAboveAndBelowIsObservableAndUnderflowRollsBack() public {
        fund(borrower, usd, 1);
        setTotal(usd, 2);
        assertEq(v.totalAvailable(address(usd)), v.available(borrower, address(usd)) + 1);
        rejected(
            borrower,
            abi.encodeCall(v.withdraw, (address(usd), 2)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(usd))
        );
        setTotal(usd, 0);
        assertEq(v.totalAvailable(address(usd)) + 1, v.available(borrower, address(usd)));
        rejected(borrower, abi.encodeCall(v.withdraw, (address(usd), 1)), stdError.arithmeticError);
    }

    function testSplitWithdrawalsAndExpiryUseEachOperationsFloor() public {
        fund(borrower, usd, 10e6);
        fund(borrower, eth, 5_999);
        vm.startPrank(borrower);
        uint256 expiry = v.subscribe();
        assertEq(v.withdraw(address(eth), 1_999), 1_999);
        vm.warp(expiry);
        assertEq(v.withdraw(address(eth), 1_001), 1_000);
        assertEq(v.withdraw(address(eth), 999), 999);
        assertEq(v.withdraw(address(eth), 2_000), 1_998);
        vm.stopPrank();
        assertEq(v.retained(address(eth)), 3);
        assertEq(eth.balanceOf(borrower), 5_996);
        assertEq(v.available(borrower, address(eth)), 0);
    }

    function testLockedCollateralNeverFinancesWithdrawalOrChangesWithDeposits() public {
        uint256 id = seedLoan();
        bytes32 previousLoan = keccak256(abi.encode(v.loan(id)));
        rejected(
            borrower,
            abi.encodeCall(v.withdraw, (address(eth), 1)),
            abi.encodeWithSelector(Accounts.InsufficientAvailable.selector, borrower, address(eth))
        );
        fund(borrower, eth, 3);
        fund(lp, eth, 4);
        vm.prank(lp);
        v.withdraw(address(eth), 3);
        vm.prank(borrower);
        v.withdraw(address(eth), 3);
        assertEq(v.available(lp, address(eth)), 1);
        assertEq(v.available(borrower, address(eth)), 0);
        assertEq(v.totalCollateral(), 1 ether);
        assertEq(keccak256(abi.encode(v.loan(id))), previousLoan);
    }

    function testFalseAndRevertingOutboundTransferKeepAllLedgerEntries() public {
        fund(borrower, usd, 1_000);
        bytes memory transferCall = abi.encodeCall(IERC20.transfer, (borrower, 999));
        vm.mockCall(address(usd), transferCall, abi.encode(false));
        rejected(
            borrower,
            abi.encodeCall(v.withdraw, (address(usd), 1_000)),
            abi.encodeWithSelector(ExactTransfer.TransferFailed.selector, address(usd))
        );
        vm.clearMockedCalls();
        bytes memory tokenError = abi.encodeWithSelector(MockToken.InsufficientBalance.selector, address(v));
        vm.mockCallRevert(address(usd), transferCall, tokenError);
        rejected(borrower, abi.encodeCall(v.withdraw, (address(usd), 1_000)), tokenError);
    }

    function testRevenueOverflowDuringWithdrawalRevertsDebitBeforeExternalTransfer() public {
        fund(borrower, usd, 1_000);
        setRetained(usd, type(uint256).max);
        rejected(borrower, abi.encodeCall(v.withdraw, (address(usd), 1_000)), stdError.arithmeticError);
    }
}
