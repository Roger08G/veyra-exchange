// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/// @dev One outstanding request per provider. Links support constant-time cancellation.
library Redemptions {
    error AlreadyQueued();
    error NotQueued();
    error UseDirectRedemption();
    error QueuePending();

    struct Request {
        address previous;
        address next;
        uint256 shares;
    }

    struct State {
        address head;
        address tail;
        uint256 pendingShares;
        mapping(address => Request) requests;
    }

    function enqueue(State storage self, address provider, uint256 shares) internal {
        if (self.requests[provider].shares != 0) revert AlreadyQueued();
        if (self.tail == address(0)) self.head = provider;
        else self.requests[self.tail].next = provider;
        self.requests[provider] = Request(self.tail, address(0), shares);
        self.tail = provider;
        self.pendingShares += shares;
    }

    function remove(State storage self, address provider) internal returns (uint256) {
        Request memory item = self.requests[provider];
        if (item.shares == 0) revert NotQueued();
        if (item.previous == address(0)) self.head = item.next;
        else self.requests[item.previous].next = item.next;
        if (item.next == address(0)) self.tail = item.previous;
        else self.requests[item.next].previous = item.previous;
        self.pendingShares -= item.shares;
        delete self.requests[provider];
        return item.shares;
    }
}
