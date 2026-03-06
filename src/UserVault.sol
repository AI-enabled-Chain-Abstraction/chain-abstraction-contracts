// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Ownable} from "@openzeppelin/contracts/access/Ownable.sol";

/**
 * @title UserVault
 * @notice User-specific vault for holding funds and executing interactions.
 * @dev Deployed by CARouter via CREATE2.
 */
contract UserVault is Ownable {
    using SafeERC20 for IERC20;

    event Executed(address indexed target, uint256 value, bytes data);
    event Swept(address indexed token, address indexed to, uint256 amount);

    constructor(address _owner) {
        _transferOwnership(_owner);
    }

    /**
     * @notice Execute a generic call.
     * @dev Only callable by the owner (CARouter).
     */
    function execute(
        address target,
        bytes calldata data,
        uint256 value
    ) external payable onlyOwner returns (bytes memory) {
        require(address(this).balance >= value, "Insufficient ETH balance");

        (bool success, bytes memory result) = target.call{value: value}(data);
        if (!success) {
            // If the call fails, we revert to ensure atomicity of the operation on this chain.
            // The CARouter or the off-chain agent can then trigger a sweep if this was part of a larger flow.
            // However, the design doc says: "Single chain atomicity: Transaction Revert".
            assembly {
                let ptr := mload(0x40)
                returndatacopy(ptr, 0, returndatasize())
                revert(ptr, returndatasize())
            }
        }

        emit Executed(target, value, data);
        return result;
    }

    /**
     * @notice Sweep funds to a specific address. Used for error recovery (Local Sweep).
     * @dev Can be restricted to owner or a specific recovery role. 
     *      For now, restricted to owner (CARouter), which validates the signed request.
     *      If amount is type(uint256).max, sweeps the entire balance.
     */
    function sweep(address token, address to, uint256 amount) external onlyOwner {
        uint256 sweepAmount = amount;
        
        if (token == address(0)) {
            uint256 balance = address(this).balance;
            if (amount == type(uint256).max) {
                sweepAmount = balance;
            }
            require(balance >= sweepAmount, "Insufficient ETH balance");
            (bool success, ) = to.call{value: sweepAmount}("");
            require(success, "ETH transfer failed");
        } else {
            uint256 balance = IERC20(token).balanceOf(address(this));
            if (amount == type(uint256).max) {
                sweepAmount = balance;
            }
            IERC20(token).safeTransfer(to, sweepAmount);
        }
        emit Swept(token, to, sweepAmount);
    }

    receive() external payable {}

    /**
     * @notice Execute a delegatecall to a helper contract.
     * @dev Callable by owner (CARouter) or self (via execute).
     *      Used for complex logic like "Swap and Bridge" where context (msg.sender) matters.
     */
    function delegateExecute(
        address target,
        bytes calldata data
    ) external payable returns (bytes memory) {
        require(msg.sender == owner() || msg.sender == address(this), "Unauthorized");

        (bool success, bytes memory result) = target.delegatecall(data);
        
        if (!success) {
            assembly {
                let ptr := mload(0x40)
                returndatacopy(ptr, 0, returndatasize())
                revert(ptr, returndatasize())
            }
        }
        
        emit Executed(target, msg.value, data);
        return result;
    }
}
