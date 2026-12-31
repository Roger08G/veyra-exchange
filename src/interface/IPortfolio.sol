// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @notice Exact, permissionless valuation of the current and following UTC minute.
interface IPortfolio {
    error InvalidBatchSize();
    error PortfolioNotReady(uint256 windowStart, uint256 processed, uint256 required);

    event PortfolioSynced(uint256 indexed windowStart, uint256 indexed price, uint256 processed, uint256 required);

    /// @return principal Outstanding principal in micro-USD.
    /// @return annualWeight Sum of principal times fixed annual basis points, before rounding.
    function portfolioTotals() external view returns (uint256 principal, uint256 annualWeight);
    function portfolioParameters()
        external
        pure
        returns (uint256 windowSeconds, uint256 batchLimit, uint256 directLimit);

    /// @notice A complete prefix covers all active IDs at the last published price.
    ///         Small portfolios can also be priced directly while a window is incomplete.
    function portfolioStatus(bool next)
        external
        view
        returns (uint256 windowStart, uint256 processed, uint256 required, bool complete);

    /// @notice Advance the selected window by up to limit positions. Never changes debt or balances.
    function syncPortfolio(bool next, uint256 limit) external returns (uint256 processed, bool complete);

    struct PositionSummary {
        uint256 id;
        uint256 status;
        uint256 principal;
        uint256 interest;
        uint256 debt;
        uint256 collateral;
        uint256 annualRateBps;
    }

    /// @notice Enumerate a bounded slice at one block for independent reconciliation.
    function portfolioPage(uint256 offset, uint256 limit) external view returns (PositionSummary[] memory page);
}
