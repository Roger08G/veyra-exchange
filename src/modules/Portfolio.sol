// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IPortfolio} from "../interface/IPortfolio.sol";
import {Loans} from "./Loans.sol";

/// @dev EC-04/05/06/07. A page is a prefix of Loans.activeIds. A window holds the exact
/// sum for every second, so no fractional carry ever passes from one borrower to another.
library Portfolio {
    uint256 internal constant WINDOW = 60;
    uint256 internal constant BATCH = 64;
    uint256 internal constant DIRECT = 8;
    // The width is fixed at deployment by the principal cap in atomic units.
    uint256 private constant NARROW_WORDS = 5;

    struct Sums {
        uint256 debt;
        uint256 impairment;
        uint256[15] debtDelta;
        uint256[15] lossDelta;
    }

    struct Window {
        uint256 start;
        uint256 price;
        uint256 cursor;
        Sums sums;
    }

    struct State {
        uint256 principal;
        uint256 annualWeight;
        Window[2] windows;
    }

    function startOf(bool next) internal view returns (uint256) {
        // Truncate the Unix timestamp to the minute. The schedule is deterministic.
        uint256 timestamp = block.timestamp;
        uint256 start = timestamp - timestamp % WINDOW;
        return next ? start + WINDOW : start;
    }

    function slot(State storage self, uint256 start) private view returns (Window storage) {
        return self.windows[(start / WINDOW) % 2];
    }

    // Invalidate both generations, including a return to a price seen earlier this minute.
    function invalidate(State storage self) internal {
        self.windows[0].price = 0;
        self.windows[1].price = 0;
    }

    function status(State storage self, uint256 start) internal view returns (uint256) {
        Window storage w = slot(self, start);
        return w.start == start && w.price != 0 ? w.cursor : 0;
    }

    function value(State storage self, Loans.State storage loans, uint256 price)
        internal
        view
        returns (uint256 principal, uint256 debt, uint256 impairment)
    {
        uint256 count = loans.activeIds.length;
        if (count == 0) return (0, 0, 0);
        uint256 start = startOf(false);
        uint256 done = status(self, start);
        if (done != count) {
            if (count > DIRECT) revert IPortfolio.PortfolioNotReady(start, done, count);
            return Loans.valuation(loans, price);
        }
        Sums storage sums = slot(self, start).sums;
        uint256 offset = block.timestamp - start;
        (uint256 lanes, uint256 bits) = packing(loans.wide);
        uint256 shift = (offset % lanes) * bits;
        uint256 mask = (1 << bits) - 1;
        debt = sums.debt + ((sums.debtDelta[offset / lanes] >> shift) & mask);
        impairment = sums.impairment + ((sums.lossDelta[offset / lanes] >> shift) & mask);
        principal = self.principal;
    }

    function packing(bool wide) private pure returns (uint256 lanes, uint256 bits) {
        return wide ? (uint256(4), uint256(64)) : (uint256(12), uint256(21));
    }

    function load(Window storage w, bool wide) private view returns (Sums memory sums) {
        if (wide) return w.sums;
        sums.debt = w.sums.debt;
        sums.impairment = w.sums.impairment;
        for (uint256 i; i < NARROW_WORDS; ++i) {
            sums.debtDelta[i] = w.sums.debtDelta[i];
            sums.lossDelta[i] = w.sums.lossDelta[i];
        }
    }

    function save(Window storage w, Sums memory sums, bool wide) private {
        if (wide) {
            w.sums = sums;
            return;
        }
        w.sums.debt = sums.debt;
        w.sums.impairment = sums.impairment;
        for (uint256 i; i < NARROW_WORDS; ++i) {
            w.sums.debtDelta[i] = sums.debtDelta[i];
            w.sums.lossDelta[i] = sums.lossDelta[i];
        }
    }

    function sync(State storage self, Loans.State storage loans, uint256 price, uint256 start, uint256 limit)
        internal
        returns (uint256 end)
    {
        checkLimit(limit);
        uint256 cursor = status(self, start);
        uint256 count = loans.activeIds.length;
        if (cursor == count) return count;
        end = cursor + limit;
        if (end > count) end = count;
        Window storage w = slot(self, start);
        Sums memory sums;
        if (cursor != 0) sums = load(w, loans.wide);
        for (uint256 i = cursor; i < end; ++i) {
            update(sums, Loans.projection(loans.positions[loans.activeIds[i]]), start, price, loans, true);
        }
        save(w, sums, loans.wide);
        w.price = price;
        w.start = start;
        w.cursor = end;
    }

    function checkLimit(uint256 limit) internal pure {
        if (limit == 0 || limit > BATCH) revert IPortfolio.InvalidBatchSize();
    }

    function opened(State storage self, Loans.State storage loans, uint256 id, uint256 price) internal {
        Loans.Projection memory p = Loans.projection(loans.positions[id]);
        self.principal += p.principal;
        self.annualWeight += p.principal * p.annualRateBps;
        uint256 count = loans.activeIds.length;
        uint256 start = startOf(false);
        for (uint256 i; i < 2; ++i) {
            Window storage w = slot(self, start);
            if (w.start == start && w.price != 0 && w.cursor == count - 1) {
                // Incomplete prefixes will see this new tail in a later batch.
                Sums memory sums = load(w, loans.wide);
                update(sums, p, start, price, loans, true);
                save(w, sums, loans.wide);
                w.cursor = count;
            } else if (i == 0 && (count == 1 || count == DIRECT + 1)) {
                // A direct valuation may have admitted the first loan above the fallback limit.
                sync(self, loans, price, start, DIRECT + 1);
            }
            start += WINDOW;
        }
    }

    /// @dev Replace a modified position or repair the prefix after Loans swaps in the last ID.
    /// If the tail was already included, remove only the closing position and shorten by one.
    function changed(
        State storage self,
        Loans.State storage loans,
        uint256 id,
        uint256 index,
        Loans.Projection memory old
    ) internal {
        uint256 remaining = loans.positions[id].principal;
        uint256 reduction = old.principal - remaining;
        self.principal -= reduction;
        self.annualWeight -= reduction * old.annualRateBps;
        uint256 start = startOf(false);
        for (uint256 i; i < 2; ++i) {
            Window storage w = slot(self, start);
            if (w.start == start && w.price != 0 && index < w.cursor) {
                Sums memory sums = load(w, loans.wide);
                update(sums, old, start, w.price, loans, false);
                if (w.cursor > loans.activeIds.length) {
                    --w.cursor;
                } else {
                    update(sums, Loans.projection(loans.positions[loans.activeIds[index]]), start, w.price, loans, true);
                }
                save(w, sums, loans.wide);
            }
            start += WINDOW;
        }
    }

    function update(
        Sums memory sums,
        Loans.Projection memory p,
        uint256 start,
        uint256 price,
        Loans.State storage loans,
        bool add
    ) private view {
        // If a loan changed mid-window, only the present and future lanes are ever read.
        uint256 base = p.lastAccrued > start ? p.lastAccrued : start;
        (uint256 interest, uint256 carry) = Loans.projectAt(p, base);
        uint256 weight = p.principal * p.annualRateBps;
        uint256 headroom;
        {
            uint256 owed = p.principal + interest;
            uint256 finalDebt = owed + (carry + weight * (WINDOW - 1 - (base - start))) / Loans.INTEREST_DENOMINATOR;
            (uint256 recovery,) = Loans.recoverable(p.collateral, price, finalDebt, loans.bonusScale);
            uint256 lost = owed > recovery ? owed - recovery : 0;
            sums.debt = add ? sums.debt + owed : sums.debt - owed;
            sums.impairment = add ? sums.impairment + lost : sums.impairment - lost;
            if (finalDebt == owed) return;
            headroom = recovery > owed ? recovery - owed : 0;
        }
        accumulate(sums, base - start, carry, weight, headroom, add, loans.wide);
    }

    /// @dev At the market caps the sum of all deltas over 59 seconds is at most
    /// 1,000 + floor(1e12 * 1,400 * 59 / (365 days * 10,000)) < 2^21, or
    /// 1,000 + floor(1e24 * 1,400 * 59 / (365 days * 10,000)) < 2^64.
    /// Each packed subtraction removes a contribution present in every affected lane.
    function accumulate(
        Sums memory sums,
        uint256 offset,
        uint256 carry,
        uint256 weight,
        uint256 headroom,
        bool add,
        bool wide
    ) private pure {
        (uint256 lanes, uint256 bits) = packing(wide);
        // The largest per-loan numerator here is below 1e28. Assemble a word in
        // registers and touch the running totals only once per word.
        for (uint256 word = offset / lanes; word < WINDOW / lanes; ++word) {
            uint256 debt = 0;
            uint256 loss = 0;
            unchecked {
                uint256 first = word * lanes;
                uint256 i = first > offset ? 0 : offset + 1 - first;
                for (; i < lanes; ++i) {
                    carry += weight;
                    uint256 delta = carry / Loans.INTEREST_DENOMINATOR;
                    debt |= delta << (i * bits);
                    if (delta > headroom) loss |= (delta - headroom) << (i * bits);
                }
            }
            sums.debtDelta[word] = add ? sums.debtDelta[word] + debt : sums.debtDelta[word] - debt;
            sums.lossDelta[word] = add ? sums.lossDelta[word] + loss : sums.lossDelta[word] - loss;
        }
    }
}
