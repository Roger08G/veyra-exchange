// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface IRiskEngine {
    struct Assessment {
        uint256 debt;
        uint256 price;
        uint256 healthBps;
        uint256 minimumSafePrice;
        uint256 requiredCollateral;
        uint256 repaid;
        uint256 seized;
        uint256 badDebt;
        uint256 returnedCollateral;
        uint256 remainingDebt;
    }

    /// @notice Read the current block. A healthy loan has zero repaid and unchanged remainingDebt.
    /// @dev minimumSafePrice uses the liquidation threshold. requiredCollateral uses the opening LTV.
    function preview(uint256 id) external view returns (Assessment memory);
}
