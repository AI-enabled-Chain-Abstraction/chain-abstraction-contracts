// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {Script, console} from "forge-std/Script.sol";
import {ICreate2Deployer} from "../src/interfaces/ICreate2Deployer.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {CARouter} from "../src/CARouter.sol";

/**
 * @title DeployCARouterScript
 * @notice Deploy CARouter (Implementation + Proxy) using CREATE2 to ensure the same address across all chains
 * @dev Requires Create2Deployer to be deployed at the same address on each chain
 *
 * Usage:
 *   CREATE2_DEPLOYER_ADDRESS=0x... \
 *   PRIVATE_KEY=0x... \
 *   forge script script/DeployCARouter.s.sol --rpc-url <RPC_URL> --broadcast --verify
 */
contract DeployCARouterScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Deploying CARouter with account:", deployer);

        // Get Create2Deployer address (must be the same on every chain)
        address create2DeployerAddress = vm.envAddress("CREATE2_DEPLOYER_ADDRESS");
        console.log("Using Create2Deployer at:", create2DeployerAddress);

        vm.startBroadcast(deployerPrivateKey);

        ICreate2Deployer create2Deployer = ICreate2Deployer(create2DeployerAddress);

        // ========== 1. Deploy Implementation ==========
        bytes32 implSalt = keccak256(abi.encodePacked("CARouter_v3.1"));
        bytes memory implBytecode = type(CARouter).creationCode;

        address implAddress = create2Deployer.computeAddress(implSalt, implBytecode);
        console.log("Predicted Implementation address:", implAddress);

        if (implAddress.code.length > 0) {
            console.log("Implementation already deployed at:", implAddress);
        } else {
            implAddress = create2Deployer.deploy(implSalt, implBytecode);
            console.log("Implementation deployed at:", implAddress);
        }

        // ========== 2. Deploy Proxy ==========
        bytes32 proxySalt = keccak256(abi.encodePacked("CARouter_Proxy_v3.1"));
        
        // Encode initialization call
        bytes memory initData = abi.encodeWithSelector(
            CARouter.initialize.selector,
            deployer  // initialOwner
        );

        // Create proxy bytecode
        bytes memory proxyBytecode = abi.encodePacked(
            type(ERC1967Proxy).creationCode,
            abi.encode(implAddress, initData)
        );

        address proxyAddress = create2Deployer.computeAddress(proxySalt, proxyBytecode);
        console.log("Predicted Proxy address:", proxyAddress);

        if (proxyAddress.code.length > 0) {
            console.log("Proxy already deployed at:", proxyAddress);
        } else {
            proxyAddress = create2Deployer.deploy(proxySalt, proxyBytecode);
            console.log("Proxy deployed at:", proxyAddress);
        }

        vm.stopBroadcast();

        console.log("\n=== Deployment Summary ===");
        console.log("Create2Deployer:    ", create2DeployerAddress);
        console.log("CARouter Impl:      ", implAddress);
        console.log("CARouter Proxy:     ", proxyAddress);
        console.log("Implementation Salt:", vm.toString(implSalt));
        console.log("Proxy Salt:         ", vm.toString(proxySalt));
        console.log("\nUse the Proxy address for all interactions.");
    }
}
