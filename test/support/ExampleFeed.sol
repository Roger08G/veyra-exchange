// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {IAggregatorV3} from "../../src/interface/IPriceOracle.sol";

contract ExampleFeed is IAggregatorV3 {
    uint8 public decimals;
    int256 internal answer;
    uint256 internal asOf;
    uint80 internal round;
    uint80 internal answered;
    bool internal offline;

    constructor(uint8 precision, int256 initial) {
        decimals = precision;
        setAnswer(initial);
    }

    function setAnswer(int256 data) public {
        setRound(round + 1, data, block.timestamp, round + 1);
    }

    function setRound(uint80 id, int256 data, uint256 timestamp, uint80 answeredInRound) public {
        (round, answer, asOf, answered) = (id, data, timestamp, answeredInRound);
    }

    function setDecimals(uint8 precision) external {
        decimals = precision;
    }

    function setOffline(bool value) external {
        offline = value;
    }

    function latestRoundData() external view returns (uint80, int256, uint256, uint256, uint80) {
        require(!offline, "feed unavailable");
        return (round, answer, asOf, asOf, answered);
    }
}
