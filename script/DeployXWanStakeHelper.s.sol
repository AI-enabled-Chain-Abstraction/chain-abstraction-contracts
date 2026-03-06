// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {Script, console} from "forge-std/Script.sol";
import {XWanStakeHelper} from "../src/helpers/XWanStakeHelper.sol";

/**
 * @title DeployXWanStakeHelperScript
 * @notice Deploy XWanStakeHelper contract
 * @dev This is a stateless helper contract intended to be delegatecalled by UserVault
 *
 * Usage:
 *   PRIVATE_KEY=0x... \
 *   forge script script/DeployXWanStakeHelper.s.sol --rpc-url <RPC_URL> --broadcast --verify
 *
 * Optional: Use CREATE2 for deterministic deployment across chains
 *   CREATE2_DEPLOYER_ADDRESS=0x... \
 *   PRIVATE_KEY=0x... \
 *   forge script script/DeployXWanStakeHelper.s.sol --rpc-url <RPC_URL> --broadcast --verify
 */
contract DeployXWanStakeHelperScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deploying XWanStakeHelper with account:", deployer);

        vm.startBroadcast(deployerPrivateKey);

        XWanStakeHelper helper = new XWanStakeHelper();

        vm.stopBroadcast();

        console.log("\n=== Deployment Summary ===");
        console.log("XWanStakeHelper deployed at:", address(helper));
        console.log("\nThis helper contract should be delegatecalled by UserVault.");
    }
}
