// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IVeyra} from "../interface/IVeyra.sol";
import {IERC20} from "../interface/IERC20.sol";
import {Accounts} from "../modules/Accounts.sol";
import {Loans} from "../modules/Loans.sol";
import {Redemptions} from "../modules/Redemptions.sol";
import {Risk} from "../modules/Risk.sol";
import {Portfolio} from "../modules/Portfolio.sol";
import {Pool} from "../modules/Pool.sol";
import {MarketPrice} from "../modules/MarketPrice.sol";
import {Access} from "../security/Access.sol";
import {ReentrancyGuard} from "../security/ReentrancyGuard.sol";

/// @notice Shared custody and accounting for one immutable market.
abstract contract MarketCore is IVeyra, ReentrancyGuard {
    using Accounts for Accounts.State;
    using Loans for Loans.State;
    using Portfolio for Portfolio.State;
    using Pool for Pool.State;
    using Redemptions for Redemptions.State;

    address public immutable usd;
    address public immutable eth;
    address public immutable admin;
    address public immutable oracle;
    address public immutable guardian;
    address public immutable treasury;
    bool public openingsPaused;
    mapping(address token => bool) public enabled;

    Accounts.State private ledger;
    Loans.State private loans;
    Pool.State private pool;
    MarketPrice.Quote internal quote;
    Risk.Settings internal settings;
    uint256 private immutable subscriptionPrice;
    uint8 public immutable debtDecimals;
    uint8 public immutable collateralDecimals;
    Redemptions.State private queue;
    Portfolio.State private portfolio;

    constructor(
        address usd_,
        address eth_,
        address admin_,
        address oracle_,
        address guardian_,
        address treasury_,
        uint8 debtPrecision,
        uint8 collateralPrecision,
        Risk.Settings memory risk
    ) {
        if (usd_ == eth_ || usd_.code.length == 0 || eth_.code.length == 0) {
            revert InvalidConfiguration();
        }
        if (
            debtPrecision < 6 || debtPrecision > 18 || collateralPrecision < 6 || collateralPrecision > 18
                || IERC20(usd_).decimals() != debtPrecision || IERC20(eth_).decimals() != collateralPrecision
                || !Risk.valid(risk, 10 ** uint256(debtPrecision))
        ) revert InvalidConfiguration();
        settings = risk;
        loans.wide = risk.marketCap > 1e12;
        subscriptionPrice = 10 * 10 ** uint256(debtPrecision);
        debtDecimals = debtPrecision;
        collateralDecimals = collateralPrecision;
        loans.configure(
            10 ** uint256(collateralPrecision), risk.maxLtv, risk.liquidationLtv, risk.bonus, risk.maxActive
        );
        address[4] memory roles = [admin_, oracle_, guardian_, treasury_];
        for (uint256 i; i < roles.length; ++i) {
            address role = roles[i];
            if (role == address(0) || role == address(this) || role == usd_ || role == eth_) {
                revert InvalidConfiguration();
            }
            for (uint256 j; j < i; ++j) {
                if (role == roles[j]) revert InvalidConfiguration();
            }
        }
        usd = usd_;
        eth = eth_;
        admin = admin_;
        oracle = oracle_;
        guardian = guardian_;
        treasury = treasury_;
        enabled[usd_] = true;
        enabled[eth_] = true;
    }

    function setEnabled(address token, bool value) external nonReentrant {
        Access.requireCaller(admin);
        if (token != usd && token != eth) revert UnsupportedAsset(token);
        if (
            !value
                && (ledger.total[token] != 0
                    || ledger.revenue[token] != 0
                    || _otherReserves(token) != 0
                    || loans.activeIds.length != 0)
        ) revert OutstandingObligations(token);
        enabled[token] = value;
        emit AssetEnabled(token, value);
    }

    function _recordPrice(uint256 value, uint256 asOf) internal {
        if (value == 0) revert InvalidPrice();
        if (quote.value != value) portfolio.invalidate();
        quote.value = value;
        quote.publishedAt = asOf;
        emit PricePublished(value, asOf);
    }

    function _currentPrice() internal view virtual returns (uint256);

    function maxActiveLoans() external view returns (uint256) {
        return loans.limit;
    }

    function pauseOpenings() external nonReentrant {
        if (msg.sender != guardian) Access.requireCaller(admin);
        if (!openingsPaused) {
            openingsPaused = true;
            emit OpeningsPauseChanged(msg.sender, true);
        }
    }

    function resumeOpenings() external nonReentrant {
        Access.requireCaller(admin);
        if (openingsPaused) {
            openingsPaused = false;
            emit OpeningsPauseChanged(msg.sender, false);
        }
    }

    function price() external view returns (uint256) {
        return quote.value;
    }

    function priceUpdatedAt() external view returns (uint256) {
        return quote.publishedAt;
    }

    function parameters()
        external
        view
        returns (
            uint256 planPrice,
            uint256 planDuration,
            uint256 maxPriceAge,
            uint256 maxLtvBps,
            uint256 liquidationLtvBps,
            uint256 bonusBps
        )
    {
        return (
            subscriptionPrice,
            Accounts.PLAN_DURATION,
            settings.maxAge,
            settings.maxLtv,
            settings.liquidationLtv,
            settings.bonus
        );
    }

    function planTerms(bool paid)
        external
        view
        returns (uint256 withdrawalBps, uint256 paymentBps, uint256 openingBps, uint256 annualBps)
    {
        (withdrawalBps, paymentBps, openingBps) = Accounts.terms(paid);
        annualBps = settings.baseRate;
    }

    function deposit(address token, uint256 amount) external nonReentrant {
        _requireEnabled(token);
        ledger.deposit(msg.sender, token, amount);
        emit Deposited(msg.sender, token, amount);
    }

    function withdraw(address token, uint256 gross) external nonReentrant returns (uint256 net) {
        _requireEnabled(token);
        uint256 fee = ledger.withdraw(msg.sender, token, gross, _otherReserves(token));
        net = gross - fee;
        emit Withdrawn(msg.sender, token, gross, net, fee, ledger.isPaid(msg.sender));
    }

    function pay(address recipient, uint256 gross) external nonReentrant returns (uint256 net) {
        _requireEnabled(usd);
        uint256 fee = ledger.pay(msg.sender, recipient, usd, gross);
        net = gross - fee;
        emit Payment(msg.sender, recipient, usd, gross, net, fee, ledger.isPaid(msg.sender));
    }

    function available(address account, address token) external view returns (uint256) {
        return ledger.balance[account][token];
    }

    function totalAvailable(address token) external view returns (uint256) {
        return ledger.total[token];
    }

    function retained(address token) external view returns (uint256) {
        return ledger.revenue[token];
    }

    function withdrawRevenue(address token, uint256 amount) external nonReentrant {
        Access.requireCaller(treasury);
        _requireEnabled(token);
        ledger.withdrawRevenue(treasury, token, amount, _otherReserves(token));
        emit RevenueWithdrawn(treasury, token, amount);
    }

    function subscribe() external nonReentrant returns (uint256) {
        return _purchasePlan(false);
    }

    function renew() external nonReentrant returns (uint256) {
        return _purchasePlan(true);
    }

    function _purchasePlan(bool renewal) private returns (uint256) {
        _requireEnabled(usd);
        (uint256 start, uint256 expiry) = ledger.subscribe(msg.sender, usd, renewal, subscriptionPrice);
        emit PlanPurchased(msg.sender, usd, subscriptionPrice, start, expiry, renewal);
        return expiry;
    }

    function plan(address account) external view returns (bool paid, uint256 expiry) {
        return (ledger.isPaid(account), ledger.expiresAt[account]);
    }

    function cash() external view returns (uint256) {
        return pool.cash;
    }

    function equity() public view returns (uint256) {
        (,,,, uint256 value) = riskSnapshot();
        return value;
    }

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
        )
    {
        return (
            settings.loanCap,
            settings.marketCap,
            settings.utilizationCap,
            settings.kink,
            settings.baseRate,
            settings.maxRate,
            settings.reserveBps
        );
    }

    function riskSnapshot()
        public
        view
        returns (uint256 principal, uint256 debt, uint256 impairment, uint256 covered, uint256 netEquity)
    {
        (principal, debt, impairment) = portfolio.value(loans, quote.value);
        covered = impairment < pool.reserve ? impairment : pool.reserve;
        netEquity = pool.cash + (debt - (impairment - covered));
    }

    function _tradingEquity() private view returns (uint256) {
        if (loans.activeIds.length != 0) {
            _requireEnabled(eth);
            _currentPrice();
        }
        return equity();
    }

    function reserve() external view returns (uint256) {
        return pool.reserve;
    }

    function uncoveredLoss() external view returns (uint256) {
        return pool.uncoveredLoss;
    }

    function fundReserve(uint256 amount) external nonReentrant {
        _requireEnabled(usd);
        if (amount == 0) revert Pool.ZeroAmount();
        ledger.debit(msg.sender, usd, amount);
        pool.reserve += amount;
        emit ReserveFunded(msg.sender, amount);
    }

    function recapitalize(uint256 amount) external nonReentrant {
        _requireEnabled(usd);
        pool.recapitalize(amount);
        ledger.debit(msg.sender, usd, amount);
        emit Recapitalized(msg.sender, amount);
    }

    function totalShares() external view returns (uint256) {
        return pool.totalShares;
    }

    function sharesOf(address provider) external view returns (uint256) {
        return pool.shares[provider];
    }

    function supply(uint256 amount) external nonReentrant returns (uint256 shares) {
        _requireEnabled(usd);
        ledger.debit(msg.sender, usd, amount);
        shares = pool.supply(msg.sender, amount, _tradingEquity());
        emit Supplied(msg.sender, amount, shares);
    }

    function redeem(uint256 shares) external nonReentrant returns (uint256 amount) {
        _requireEnabled(usd);
        if (queue.head != address(0)) revert Redemptions.QueuePending();
        return _redeem(msg.sender, shares, _tradingEquity());
    }

    function _redeem(address owner, uint256 shares, uint256 value) private returns (uint256 amount) {
        amount = pool.redeem(owner, shares, value);
        ledger.credit(owner, usd, amount);
        emit Redeemed(owner, shares, amount);
    }

    function redemptionQueue() external view returns (address head, address tail, uint256 pendingShares) {
        return (queue.head, queue.tail, queue.pendingShares);
    }

    function redemptionRequest(address provider) external view returns (uint256 shares, address next) {
        Redemptions.Request storage item = queue.requests[provider];
        return (item.shares, item.next);
    }

    function requestRedemption(uint256 shares) external nonReentrant {
        _requireEnabled(usd);
        uint256 value = pool.preview(msg.sender, shares, _tradingEquity());
        if (value == 0) revert Pool.ZeroAmount();
        if (queue.head == address(0) && value <= pool.cash) revert Redemptions.UseDirectRedemption();
        queue.enqueue(msg.sender, shares);
        emit RedemptionRequested(msg.sender, shares);
    }

    function cancelRedemption() external nonReentrant {
        uint256 shares = queue.remove(msg.sender);
        emit RedemptionCancelled(msg.sender, shares);
    }

    function processRedemption() external nonReentrant returns (uint256 amount) {
        _requireEnabled(usd);
        address owner = queue.head;
        uint256 shares = queue.remove(owner);
        uint256 value = _tradingEquity();
        // Release dust to the owner rather than burning it for zero or stalling the queue.
        if (pool.preview(owner, shares, value) == 0) {
            emit RedemptionCancelled(owner, shares);
            return 0;
        }
        return _redeem(owner, shares, value);
    }

    function quoteRate(uint256 principal) external view returns (uint256) {
        return _quoteRate(principal);
    }

    function _quoteRate(uint256 principal) private view returns (uint256) {
        if (openingsPaused) revert OpeningsArePaused();
        if (queue.head != address(0)) revert Redemptions.QueuePending();
        _requireMarket();
        _currentPrice();
        if (principal == 0) revert Loans.InvalidLoanTerms();
        if (loans.activeIds.length >= loans.limit) revert Loans.ActiveLoanLimitReached();
        if (principal > pool.cash) revert Pool.InsufficientCash();
        (uint256 outstanding,, uint256 impairment,,) = riskSnapshot();
        if (impairment != 0) revert Risk.ImpairedMarket();
        return Risk.rate(settings, pool.cash, outstanding, principal);
    }

    function openLoan(uint256 principal, uint256 collateral) external nonReentrant returns (uint256) {
        return _openLoan(principal, collateral, settings.maxRate);
    }

    function openLoanBounded(uint256 principal, uint256 collateral, uint256 maxAnnualBps)
        external
        nonReentrant
        returns (uint256)
    {
        return _openLoan(principal, collateral, maxAnnualBps);
    }

    function _openLoan(uint256 principal, uint256 collateral, uint256 maxAnnualBps) private returns (uint256 id) {
        uint256 annualBps = _quoteRate(principal);
        if (annualBps > maxAnnualBps) revert Risk.RateLimitExceeded();
        (,, uint256 openingBps) = Accounts.terms(ledger.isPaid(msg.sender));
        id = loans.open(msg.sender, principal, collateral, quote.value, annualBps, openingBps);
        portfolio.opened(loans, id, quote.value);
        uint256 fee = Accounts.fee(principal, openingBps);
        pool.lend(principal);
        ledger.debit(msg.sender, eth, collateral);
        ledger.credit(msg.sender, usd, principal - fee);
        uint256 contribution = Risk.reserveShare(settings, fee);
        ledger.collect(usd, fee - contribution);
        pool.reserve += contribution;
        emit ReserveAccrued(id, contribution);
        emit LoanOpened(id, msg.sender, usd, principal, principal - fee, fee, collateral, annualBps, openingBps);
    }

    function repay(uint256 id, uint256 amount) external nonReentrant {
        _repay(id, amount, false);
    }

    function repayAll(uint256 id) external nonReentrant returns (uint256) {
        return _repay(id, 0, true);
    }

    function _repay(uint256 id, uint256 requested, bool full) private returns (uint256 amount) {
        _requireMarket();
        Loans.Projection memory old = Loans.projection(loans.positions[id]);
        uint256 index = loans.activeIndex[id];
        (uint256 interestPaid, uint256 principalPaid, uint256 released) = loans.repay(msg.sender, id, requested, full);
        portfolio.changed(loans, id, index, old);
        amount = interestPaid + principalPaid;
        ledger.debit(msg.sender, usd, amount);
        pool.collect(amount);
        if (released != 0) ledger.credit(msg.sender, eth, released);
        emit Repaid(id, msg.sender, interestPaid, principalPaid, released);
    }

    function liquidate(uint256 id) external nonReentrant {
        _requireMarket();
        uint256 executionPrice = _currentPrice();
        Loans.Projection memory old = Loans.projection(loans.positions[id]);
        uint256 index = loans.activeIndex[id];
        Loans.Settlement memory result = loans.liquidate(msg.sender, id, executionPrice);
        portfolio.changed(loans, id, index, old);
        ledger.debit(msg.sender, usd, result.repaid);
        pool.collect(result.repaid);
        if (result.badDebt != 0) {
            uint256 covered = pool.settleLoss(result.badDebt);
            emit LossSettled(id, result.badDebt, covered, result.badDebt - covered);
        }
        ledger.credit(msg.sender, eth, result.seized);
        if (result.returnedCollateral != 0) ledger.credit(result.borrower, eth, result.returnedCollateral);
        emit Liquidated(
            id,
            msg.sender,
            result.borrower,
            result.debt,
            result.repaid,
            result.interestPaid,
            result.principalPaid,
            result.badDebt,
            result.seized,
            result.returnedCollateral,
            executionPrice
        );
    }

    function portfolioTotals() external view returns (uint256 principal, uint256 annualWeight) {
        return (portfolio.principal, portfolio.annualWeight);
    }

    function portfolioParameters()
        external
        pure
        returns (uint256 windowSeconds, uint256 batchLimit, uint256 directLimit)
    {
        return (Portfolio.WINDOW, Portfolio.BATCH, Portfolio.DIRECT);
    }

    function portfolioStatus(bool next)
        external
        view
        returns (uint256 windowStart, uint256 processed, uint256 required, bool complete)
    {
        windowStart = Portfolio.startOf(next);
        processed = portfolio.status(windowStart);
        required = loans.activeIds.length;
        complete = processed == required;
    }

    function syncPortfolio(bool next, uint256 limit) external nonReentrant returns (uint256 processed, bool complete) {
        uint256 start = Portfolio.startOf(next);
        processed = portfolio.sync(loans, quote.value, start, limit);
        uint256 required = loans.activeIds.length;
        complete = processed == required;
        emit PortfolioSynced(start, quote.value, processed, required);
    }

    function portfolioPage(uint256 offset, uint256 limit) external view returns (PositionSummary[] memory page) {
        Portfolio.checkLimit(limit);
        uint256 count = loans.activeIds.length;
        uint256 length = offset < count ? count - offset : 0;
        if (length > limit) length = limit;
        page = new PositionSummary[](length);
        for (uint256 i; i < length; ++i) {
            uint256 id = loans.activeIds[offset + i];
            Loans.Position storage p = loans.positions[id];
            (uint256 interest,) = loans.projected(id);
            page[i] = PositionSummary(
                id, uint256(p.status), p.principal, interest, p.principal + interest, p.collateral, p.annualRateBps
            );
        }
    }

    function activeLoan(address borrower) external view returns (uint256) {
        return loans.activeId[borrower];
    }

    function activeLoanCount() external view returns (uint256) {
        return loans.activeIds.length;
    }

    function activeLoanIdAt(uint256 index) external view returns (uint256) {
        return loans.activeIds[index];
    }

    function loanOpenedAt(uint256 id) external view returns (uint256) {
        return loans.positions[id].openedAt;
    }

    function totalCollateral() external view returns (uint256) {
        return loans.totalCollateral;
    }

    function loan(uint256 id) external view returns (LoanView memory result) {
        Loans.Position storage position = loans.positions[id];
        result.borrower = position.borrower;
        result.status = uint8(position.status);
        result.principal = position.principal;
        (result.interest, result.remainder) = loans.projected(id);
        result.debt = result.principal + result.interest;
        result.lastAccrued = position.lastAccrued;
        result.annualRateBps = position.annualRateBps;
        result.openingFeeBps = position.openingFeeBps;
        result.collateral = position.collateral;
    }

    function _requireEnabled(address token) internal view virtual {
        if (!enabled[token]) revert AssetDisabled(token);
    }

    function _requireMarket() private view {
        _requireEnabled(usd);
        _requireEnabled(eth);
    }

    function _otherReserves(address token) private view returns (uint256) {
        return token == usd ? pool.cash + pool.reserve : loans.totalCollateral;
    }
}
