// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

import {Script} from "forge-std/Script.sol";
import {Veyra} from "../../src/core/Veyra.sol";
import {MockUSD} from "../../src/tokens/MockUSD.sol";
import {MockETH} from "../../src/tokens/MockETH.sol";

/// @notice Deploy the reference market using local Anvil accounts.
contract DeployVeyra is Script {
    error LocalChainRequired();
    error InvalidMinter();

    function run(address minter, address admin, address oracle, address guardian, address treasury)
        external
        returns (Veyra market)
    {
        if (block.chainid != 31337) revert LocalChainRequired();
        if (minter == address(0) || minter == admin || minter == oracle || minter == guardian || minter == treasury) {
            revert InvalidMinter();
        }
        vm.startBroadcast(minter);
        MockUSD usd = new MockUSD(minter);
        MockETH eth = new MockETH(minter);
        market = new Veyra(address(usd), address(eth), admin, oracle, guardian, treasury);
        vm.stopBroadcast();
        vm.startBroadcast(oracle);
        market.publishPrice(2_000e6);
        vm.stopBroadcast();
    }
}
