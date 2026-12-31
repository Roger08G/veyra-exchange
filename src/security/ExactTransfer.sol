// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IERC20} from "../interface/IERC20.sol";

library ExactTransfer {
    error TransferFailed(address token);
    error InexactTransfer(address token);
    error InsufficientBacking(address token, uint256 balance, uint256 required);

    function pull(address token, address owner, uint256 amount) internal {
        IERC20 asset = IERC20(token);
        uint256 ownerBefore = asset.balanceOf(owner);
        uint256 custodyBefore = asset.balanceOf(address(this));
        execute(token, abi.encodeCall(IERC20.transferFrom, (owner, address(this), amount)));
        verifyDelta(token, ownerBefore, asset.balanceOf(owner), amount);
        verifyDelta(token, asset.balanceOf(address(this)), custodyBefore, amount);
    }

    /// @param remaining All obligations in this token after the proposed withdrawal.
    function push(address token, address recipient, uint256 amount, uint256 remaining) internal {
        IERC20 asset = IERC20(token);
        uint256 custodyBefore = asset.balanceOf(address(this));
        uint256 recipientBefore = asset.balanceOf(recipient);
        execute(token, abi.encodeCall(IERC20.transfer, (recipient, amount)));
        uint256 custodyAfter = asset.balanceOf(address(this));
        verifyDelta(token, custodyBefore, custodyAfter, amount);
        verifyDelta(token, asset.balanceOf(recipient), recipientBefore, amount);
        if (custodyAfter < remaining) revert InsufficientBacking(token, custodyAfter, remaining);
    }

    // Legacy ERC-20s may return no data. Both balance deltas are mandatory in either case.
    function execute(address token, bytes memory data) private {
        (bool success, bytes memory result) = token.call(data);
        if (!success) {
            assembly ("memory-safe") {
                revert(add(result, 32), mload(result))
            }
        }
        if (result.length != 0 && (result.length != 32 || abi.decode(result, (uint256)) != 1)) {
            revert TransferFailed(token);
        }
    }

    function verifyDelta(address token, uint256 higher, uint256 lower, uint256 expected) private pure {
        if (lower > higher || higher - lower != expected) revert InexactTransfer(token);
    }
}
