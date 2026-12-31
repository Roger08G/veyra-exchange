// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

interface ISolvency {
    event ReserveAccrued(uint256 indexed loanId, uint256 amount);
    event LossSettled(uint256 indexed loanId, uint256 grossLoss, uint256 covered, uint256 borneByPool);
    event ReserveFunded(address indexed contributor, uint256 amount);
    event Recapitalized(address indexed contributor, uint256 amount);
    event RedemptionRequested(address indexed provider, uint256 shares);
    event RedemptionCancelled(address indexed provider, uint256 shares);

    function riskParameters()
        external
        view
        returns (
            uint256 loanCap,
            uint256 marketCap,
            uint256 maxUtilizationBps,
            uint256 kinkBps,
            uint256 baseRateBps,
            uint256 maxRateBps,
            uint256 reserveBps
        );
    /// @notice Uses the last published price even if stale. Check priceUpdatedAt before quoting trades.
    /// @dev A large portfolio requires the current window to be complete (see IPortfolio).
    ///      The single reserve covers aggregate impairment once. Net equity excludes its unused balance.
    function riskSnapshot()
        external
        view
        returns (uint256 principal, uint256 debt, uint256 impairment, uint256 covered, uint256 netEquity);
    function reserve() external view returns (uint256);
    function uncoveredLoss() external view returns (uint256);
    /// @notice Permanently contribute available debt tokens to the loss reserve without minting shares.
    function fundReserve(uint256 amount) external;
    /// @notice Replenish realized losses for current providers from the caller's own balance.
    function recapitalize(uint256 amount) external;
    /// @notice Check market admission and quote annual basis points. Does not check borrower eligibility.
    function quoteRate(uint256 principal) external view returns (uint256);
    function openLoanBounded(uint256 principal, uint256 collateral, uint256 maxAnnualBps) external returns (uint256);
    function redemptionQueue() external view returns (address head, address tail, uint256 pendingShares);
    function redemptionRequest(address provider) external view returns (uint256 shares, address next);
    /// @notice Queue shares at their future redemption value. One outstanding request per provider.
    function requestRedemption(uint256 shares) external;
    function cancelRedemption() external;
    /// @notice Pay only the first provider at execution value. A zero payout cancels without burning.
    function processRedemption() external returns (uint256 amount);
}
