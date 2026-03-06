// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {Script, console} from "forge-std/Script.sol";
import {ICreate2Deployer} from "../src/interfaces/ICreate2Deployer.sol";
import {CARouter} from "../src/CARouter.sol";
import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";

/**
 * @title UpgradeCARouterScript
 * @notice Upgrade CARouter implementation using CREATE2
 * @dev Deploys new implementation and calls upgradeToAndCall on proxy
 *
 * Usage:
 *   CREATE2_DEPLOYER_ADDRESS=0x... \
 *   CAROUTER_PROXY_ADDRESS=0x... \
 *   NEW_IMPL_SALT=CARouter_Implementation_v2.1 \
 *   PRIVATE_KEY=0x... \
 *   forge script script/UpgradeCARouter.s.sol --rpc-url <RPC_URL> --broadcast --verify
 */
contract UpgradeCARouterScript is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);

        console.log("Upgrading CARouter with account:", deployer);

        // Get addresses
        address create2DeployerAddress = vm.envAddress("CREATE2_DEPLOYER_ADDRESS");
        address proxyAddress = vm.envAddress("CAROUTER_PROXY_ADDRESS");
        string memory newImplSaltStr = vm.envString("NEW_IMPL_SALT"); // CARouter_v3.0
        
        console.log("Create2Deployer:", create2DeployerAddress);
        console.log("Proxy Address:", proxyAddress);
        console.log("New Impl Salt:", newImplSaltStr);

        // Verify caller is owner
        CARouter router = CARouter(proxyAddress);
        require(router.owner() == deployer, "Caller is not owner");
        console.log("Owner verification passed");

        vm.startBroadcast(deployerPrivateKey);

        ICreate2Deployer create2Deployer = ICreate2Deployer(create2DeployerAddress);

        // Deploy new implementation
        bytes32 newImplSalt = keccak256(abi.encodePacked(newImplSaltStr));
        bytes memory implBytecode = type(CARouter).creationCode;

        address newImplAddress = create2Deployer.computeAddress(newImplSalt, implBytecode);
        console.log("Predicted new Implementation address:", newImplAddress);

        if (newImplAddress.code.length > 0) {
            console.log("New implementation already deployed at:", newImplAddress);
        } else {
            newImplAddress = create2Deployer.deploy(newImplSalt, implBytecode);
            console.log("New implementation deployed at:", newImplAddress);
        }

        // Upgrade proxy to new implementation
        // Note: No reinitialization needed for simple upgrades
        UUPSUpgradeable(proxyAddress).upgradeTo(newImplAddress);
        console.log("Proxy upgraded to new implementation");

        vm.stopBroadcast();

        console.log("\n=== Upgrade Summary ===");
        console.log("Proxy Address:          ", proxyAddress);
        console.log("New Implementation:     ", newImplAddress);
        console.log("New Implementation Salt:", vm.toString(newImplSalt));
    }
}
