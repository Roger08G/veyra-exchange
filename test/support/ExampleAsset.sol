// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {MockToken} from "../../src/tokens/MockToken.sol";

/// @dev Stand-in for an already deployed token; never deployed by the market.
contract ExampleAsset is MockToken {
    constructor(uint8 precision) MockToken("Test asset", "TST", precision, msg.sender) {}
}
