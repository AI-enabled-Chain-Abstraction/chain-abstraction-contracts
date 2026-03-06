// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

interface ICreate2Deployer {
    function deploy(bytes32 salt, bytes memory bytecode) external returns (address deployed);
    function computeAddress(bytes32 salt, bytes memory bytecode) external view returns (address predicted);
    function computeAddressWithHash(bytes32 salt, bytes32 bytecodeHash) external view returns (address predicted);
}
