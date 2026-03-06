// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

library ChainAbstractionStructs {
    struct Operation {
        uint256 chainId;    // Target chain ID
        uint256 nonce;      // Anti-replay nonce
        address target;     // Interaction target
        bytes data;         // Interaction data
        uint256 value;      // Attached ETH amount
        address refundTo;   // Refund recipient address
        address refundToken;// Refund token address (address(0) for ETH)
        uint256 deadline;   // Validity deadline
    }

    struct Batch {
        Operation[] contents;
    }

    // EIP-712 TypeHashes
    bytes32 public constant OPERATION_TYPEHASH = keccak256(
        "Operation(uint256 chainId,uint256 nonce,address target,bytes data,uint256 value,address refundTo,address refundToken,uint256 deadline)"
    );

    // Note: Batch typehash usually depends on how you want to sign arrays. 
    // Often we sign the array hash or the struct containing the array.
    // For simplicity and standard compliance, we usually define the struct that holds the array.
    // However, OpenZeppelin EIP712 usually expects a struct hash.
    // Let's assume we sign the Batch struct.
    // Type definition for array is usually `Operation[] contents`.
    bytes32 public constant BATCH_TYPEHASH = keccak256(
        "Batch(Operation[] contents)Operation(uint256 chainId,uint256 nonce,address target,bytes data,uint256 value,address refundTo,address refundToken,uint256 deadline)"
    );
}
