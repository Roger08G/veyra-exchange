// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {ExactTransfer} from "../../src/security/ExactTransfer.sol";
import {ExternalFixture} from "../support/ExternalFixture.sol";

contract LegacyAsset {
    uint8 public constant decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    bool public charge;

    constructor() {
        balanceOf[msg.sender] = 100e18;
    }

    function approve(address spender, uint256 amount) external {
        allowance[msg.sender][spender] = amount;
    }

    function enableFee() external {
        charge = true;
    }

    function transferFrom(address from, address to, uint256 amount) external {
        allowance[from][msg.sender] -= amount;
        move(from, to, amount);
    }

    function transfer(address to, uint256 amount) external {
        move(msg.sender, to, amount);
    }

    function move(address from, address to, uint256 amount) private {
        balanceOf[from] -= amount;
        balanceOf[to] += charge ? amount - 1 : amount;
    }
}

contract ExternalAssetTest is ExternalFixture {
    function testEmptyReturnMustStillMoveExactlyTheExpectedAmount() public {
        LegacyAsset token = new LegacyAsset();
        pair.debt = address(token);
        v = createMarket();
        token.approve(address(v), 100e18);
        v.deposit(address(token), 50e18);
        v.withdraw(address(token), 10e18);
        assertEq(token.balanceOf(address(this)), 59.99e18);
        assertEq(v.retained(address(token)), 0.01e18);
        token.enableFee();
        vm.expectRevert(abi.encodeWithSelector(ExactTransfer.InexactTransfer.selector, address(token)));
        v.deposit(address(token), 10e18);
        vm.expectRevert(abi.encodeWithSelector(ExactTransfer.InexactTransfer.selector, address(token)));
        v.withdraw(address(token), 10e18);
        assertEq(v.available(address(this), address(token)), 40e18);
        assertEq(token.balanceOf(address(v)), 40.01e18);
    }

    function testRejectMalformedReturnData() public {
        bytes memory data = abi.encodeCall(debt.transferFrom, (address(this), address(v), 1));
        vm.mockCall(address(debt), data, hex"01");
        vm.expectRevert(abi.encodeWithSelector(ExactTransfer.TransferFailed.selector, address(debt)));
        v.deposit(address(debt), 1);
        vm.mockCall(address(debt), data, abi.encode(uint256(2)));
        vm.expectRevert(abi.encodeWithSelector(ExactTransfer.TransferFailed.selector, address(debt)));
        v.deposit(address(debt), 1);
        assertEq(v.totalAvailable(address(debt)), 0);
    }
}
