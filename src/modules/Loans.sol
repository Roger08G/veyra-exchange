// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {FullMath} from "../libraries/FullMath.sol";

/// @dev EC-05 through EC-07. All amounts use the native units of their respective tokens.
library Loans {
    uint256 private constant BPS = 10_000;
    uint256 internal constant INTEREST_DENOMINATOR = BPS * 365 days;

    error InvalidLoanTerms();
    error ActiveLoanExists();
    error ActiveLoanLimitReached();
    error InactiveLoan();
    error NotBorrower();
    error SelfLiquidation();
    error OpeningLtvExceeded();
    error NotLiquidatable();
    error InvalidRepayment();

    enum Status {
        None,
        Active,
        Repaid,
        Liquidated
    }

    struct Position {
        address borrower;
        Status status;
        uint256 principal;
        uint256 collateral;
        uint256 interest;
        uint256 remainder;
        uint256 openedAt;
        uint256 lastAccrued;
        uint256 annualRateBps;
        uint256 openingFeeBps;
    }

    /// @dev Only the six financial fields needed to mark a position.
    struct Projection {
        uint256 principal;
        uint256 collateral;
        uint256 interest;
        uint256 remainder;
        uint256 lastAccrued;
        uint256 annualRateBps;
    }

    struct State {
        uint64 collateralUnit;
        uint64 bonusScale;
        uint16 maxLtv;
        uint16 liquidationLtv;
        uint16 limit;
        bool wide;
        uint256 lastId;
        uint256 totalCollateral;
        mapping(address => uint256) activeId;
        mapping(uint256 => Position) positions;
        uint256[] activeIds;
        mapping(uint256 => uint256) activeIndex;
    }

    struct Settlement {
        address borrower;
        uint256 debt;
        uint256 repaid;
        uint256 badDebt;
        uint256 seized;
        uint256 returnedCollateral;
        uint256 interestPaid;
        uint256 principalPaid;
    }

    function configure(
        State storage self,
        uint256 unit,
        uint16 maxLtv,
        uint16 liquidationLtv,
        uint16 bonus,
        uint16 limit
    ) internal {
        // Validated by Risk.valid: unit <= 1e18 and bonus <= 10_000.
        self.collateralUnit = uint64(unit);
        self.bonusScale = uint64(unit * (BPS + bonus) / BPS);
        self.maxLtv = maxLtv;
        self.liquidationLtv = liquidationLtv;
        self.limit = limit;
    }

    function open(
        State storage self,
        address borrower,
        uint256 principal,
        uint256 collateral,
        uint256 price,
        uint256 annualRateBps,
        uint256 openingFeeBps
    ) internal returns (uint256 id) {
        if (principal == 0 || collateral == 0 || price == 0 || openingFeeBps >= BPS) {
            revert InvalidLoanTerms();
        }
        if (self.activeId[borrower] != 0) revert ActiveLoanExists();
        if (self.activeIds.length >= self.limit) revert ActiveLoanLimitReached();
        if (FullMath.scaledProductLessThan(collateral, price, self.maxLtv, principal, self.collateralUnit * BPS)) {
            revert OpeningLtvExceeded();
        }

        id = ++self.lastId;
        Position storage position = self.positions[id];
        position.borrower = borrower;
        position.status = Status.Active;
        position.principal = principal;
        position.collateral = collateral;
        position.openedAt = block.timestamp;
        position.lastAccrued = block.timestamp;
        position.annualRateBps = annualRateBps;
        position.openingFeeBps = openingFeeBps;
        self.activeId[borrower] = id;
        self.activeIndex[id] = self.activeIds.length;
        self.activeIds.push(id);
        self.totalCollateral += collateral;
    }

    function projected(State storage self, uint256 id) internal view returns (uint256 interest, uint256 remainder) {
        Position storage position = self.positions[id];
        if (position.status == Status.None) revert InactiveLoan();
        if (position.status != Status.Active) return (0, 0);
        return projectActive(position);
    }

    function totalDebt(State storage self) internal view returns (uint256 debt) {
        (, debt,) = valuation(self, 0);
    }

    /// @dev A zero quote requests nominal debt only. Each shortfall uses liquidation rounding.
    function valuation(State storage self, uint256 price)
        internal
        view
        returns (uint256 principal, uint256 debt, uint256 impairment)
    {
        uint256 count = self.activeIds.length;
        for (uint256 i; i < count; ++i) {
            Position storage position = self.positions[self.activeIds[i]];
            (uint256 interest,) = projectActive(position);
            uint256 owed = position.principal + interest;
            principal += position.principal;
            debt += owed;
            if (price != 0) {
                (uint256 recovery,) = recoverable(position.collateral, price, owed, self.bonusScale);
                impairment += owed - recovery;
            }
        }
    }

    function projectActive(Position storage position) private view returns (uint256 interest, uint256 remainder) {
        return projectAt(projection(position), block.timestamp);
    }

    function projection(Position storage position) internal view returns (Projection memory) {
        return Projection(
            position.principal,
            position.collateral,
            position.interest,
            position.remainder,
            position.lastAccrued,
            position.annualRateBps
        );
    }

    function projectAt(Projection memory position, uint256 timestamp)
        internal
        pure
        returns (uint256 interest, uint256 remainder)
    {
        uint256 elapsed = timestamp - position.lastAccrued;
        uint256 rate = position.annualRateBps;
        interest = position.interest;
        remainder = position.remainder;
        if (elapsed == 0 || rate == 0) return (interest, remainder);

        // Split principal*elapsed into whole units and a residual before multiplying by rate.
        // This also covers a large elapsed value when rate*elapsed itself would overflow.
        uint256 denominator = INTEREST_DENOMINATOR;
        uint256 principal = position.principal;
        uint256 whole = FullMath.mulDiv(principal, elapsed, denominator);
        uint256 residual = mulmod(principal, elapsed, denominator);
        interest += whole * rate + FullMath.mulDiv(residual, rate, denominator);
        remainder += mulmod(residual, rate, denominator);
        if (remainder >= denominator) {
            ++interest;
            remainder -= denominator;
        }
    }

    function repay(State storage self, address borrower, uint256 id, uint256 amount, bool full)
        internal
        returns (uint256 interestPaid, uint256 principalPaid, uint256 releasedCollateral)
    {
        Position storage position = self.positions[id];
        if (position.status != Status.Active) revert InactiveLoan();
        if (position.borrower != borrower) revert NotBorrower();
        (uint256 interest, uint256 remainder) = projectActive(position);
        uint256 debt = position.principal + interest;
        if (full) amount = debt;
        if (amount == 0 || amount > debt) revert InvalidRepayment();
        interestPaid = amount > interest ? interest : amount;
        principalPaid = amount - interestPaid;
        if (amount == debt) {
            releasedCollateral = position.collateral;
            close(self, id, position, Status.Repaid);
        } else {
            position.principal -= principalPaid;
            position.interest = interest - interestPaid;
            position.remainder = remainder;
            position.lastAccrued = block.timestamp;
        }
    }

    function recoverable(uint256 collateral, uint256 price, uint256 debt, uint256 bonusScale)
        internal
        pure
        returns (uint256 amount, bool seizeAll)
    {
        // Compare wide products before division so an uncapped recovery need not fit uint256.
        seizeAll = FullMath.scaledProductLessThan(collateral, price, 1, debt, bonusScale);
        amount = seizeAll ? FullMath.mulDivUp(collateral, price, bonusScale) : debt;
    }

    function liquidate(State storage self, address liquidator, uint256 id, uint256 price)
        internal
        returns (Settlement memory settlement)
    {
        Position storage position = self.positions[id];
        if (position.status != Status.Active) revert InactiveLoan();
        if (liquidator == position.borrower) revert SelfLiquidation();
        if (price == 0) revert InvalidLoanTerms();
        (uint256 interest,) = projectActive(position);
        uint256 debt = position.principal + interest;
        uint256 collateral = position.collateral;
        if (!FullMath.scaledProductLessThan(collateral, price, self.liquidationLtv, debt, self.collateralUnit * BPS)) {
            revert NotLiquidatable();
        }

        bool seizeAll;
        (settlement.repaid, seizeAll) = recoverable(collateral, price, debt, self.bonusScale);
        if (seizeAll) {
            settlement.seized = collateral;
        } else {
            settlement.seized = FullMath.mulDivUp(debt, self.bonusScale, price);
        }
        settlement.borrower = position.borrower;
        settlement.debt = debt;
        settlement.badDebt = debt - settlement.repaid;
        settlement.returnedCollateral = collateral - settlement.seized;
        settlement.interestPaid = settlement.repaid > interest ? interest : settlement.repaid;
        settlement.principalPaid = settlement.repaid - settlement.interestPaid;
        close(self, id, position, Status.Liquidated);
    }

    function close(State storage self, uint256 id, Position storage position, Status status) private {
        uint256 index = self.activeIndex[id];
        uint256 lastIndex = self.activeIds.length - 1;
        if (index != lastIndex) {
            uint256 moved = self.activeIds[lastIndex];
            self.activeIds[index] = moved;
            self.activeIndex[moved] = index;
        }
        self.activeIds.pop();
        delete self.activeIndex[id];
        delete self.activeId[position.borrower];
        self.totalCollateral -= position.collateral;
        position.collateral = 0;
        position.principal = 0;
        position.interest = 0;
        position.remainder = 0;
        position.lastAccrued = block.timestamp;
        position.status = status;
    }
}
