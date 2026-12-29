// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {VeyraFixture} from "../support/VeyraFixture.sol";
import {IERC20} from "../../src/interface/IERC20.sol";
import {StdStorage, stdStorage} from "forge-std/StdStorage.sol";

abstract contract AccountsCaseBase is VeyraFixture {
    using stdStorage for StdStorage;

    function stateDigest() internal view returns (bytes32 digest) {
        address[4] memory subjects = [borrower, lp, liquidator, treasury];
        IERC20[2] memory assets = [IERC20(address(usd)), IERC20(address(eth))];
        digest = keccak256(
            abi.encode(
                v.cash(),
                v.equity(),
                v.totalShares(),
                v.totalCollateral(),
                v.activeLoanCount(),
                v.reserve(),
                v.uncoveredLoss()
            )
        );
        for (uint256 t; t < assets.length; ++t) {
            IERC20 asset = assets[t];
            digest = keccak256(
                abi.encode(
                    digest,
                    asset.balanceOf(address(v)),
                    v.enabled(address(asset)),
                    v.totalAvailable(address(asset)),
                    v.retained(address(asset))
                )
            );
            for (uint256 i; i < subjects.length; ++i) {
                address who = subjects[i];
                digest = keccak256(
                    abi.encode(
                        digest, asset.balanceOf(who), asset.allowance(who, address(v)), v.available(who, address(asset))
                    )
                );
            }
        }
        for (uint256 i; i < subjects.length; ++i) {
            address who = subjects[i];
            (bool paid, uint256 expiry) = v.plan(who);
            uint256 id = v.activeLoan(who);
            digest = keccak256(abi.encode(digest, paid, expiry, id, v.sharesOf(who)));
            if (id != 0) digest = keccak256(abi.encode(digest, v.loan(id)));
        }
    }

    function rejected(address caller, bytes memory data, bytes memory expected) internal {
        bytes32 before = stateDigest();
        vm.prank(caller);
        (bool ok, bytes memory reason) = address(v).call(data);
        assertFalse(ok);
        assertEq(reason, expected);
        assertEq(stateDigest(), before, "a rejected call changed observable state");
    }

    function setTotal(IERC20 asset, uint256 value) internal {
        stdstore.target(address(v)).sig(v.totalAvailable.selector).with_key(address(asset)).checked_write(value);
    }

    function setRetained(IERC20 asset, uint256 value) internal {
        stdstore.target(address(v)).sig(v.retained.selector).with_key(address(asset)).checked_write(value);
    }

    function setAvailable(address who, IERC20 asset, uint256 value) internal {
        stdstore.target(address(v))
            .sig(v.available.selector)
            .with_key(who)
            .with_key(address(asset))
            .checked_write(value);
    }

    function seedLoan() internal returns (uint256) {
        fund(lp, usd, 2_000e6);
        vm.prank(lp);
        v.supply(2_000e6);
        fund(borrower, eth, 1 ether);
        publish(2_000e6);
        vm.prank(borrower);
        return v.openLoan(1_000e6, 1 ether);
    }
}
