// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {UUPSUpgradeable} from "@openzeppelin/contracts-upgradeable/proxy/utils/UUPSUpgradeable.sol";
import {OwnableUpgradeable} from "@openzeppelin/contracts-upgradeable/access/OwnableUpgradeable.sol";
import {ECDSA} from "@openzeppelin/contracts/utils/cryptography/ECDSA.sol";
import {ChainAbstractionStructs} from "./libraries/ChainAbstractionStructs.sol";
import {UserVault} from "./UserVault.sol";

/**
 * @title CARouter
 * @notice Central Authority Router for Chain Abstraction (Upgradeable via UUPS).
 * @dev Handles signature verification, UserVault deployment, and execution routing.
 */
contract CARouter is UUPSUpgradeable, OwnableUpgradeable {
    using ChainAbstractionStructs for ChainAbstractionStructs.Operation;
    using ChainAbstractionStructs for ChainAbstractionStructs.Batch;

    // ============ Constants ============

    /// @notice EIP-712 domain separator (includes verifyingContract, no chainId since Operation has chainId)
    bytes32 public constant DOMAIN_TYPEHASH = keccak256("EIP712Domain(string name,string version,address verifyingContract)");
    bytes32 public constant DOMAIN_NAME_HASH = keccak256("CARouter");
    bytes32 public constant DOMAIN_VERSION_HASH = keccak256("1.0.0");

    // ============ State Variables ============

    /// @notice Mapping from user to their UserVault address
    mapping(address => address) public userVaults;
    
    /// @notice Mapping from user to nonce to prevent replay
    mapping(address => mapping(uint256 => bool)) public usedNonces;

    // ============ Events ============

    event VaultDeployed(address indexed user, address indexed vault);
    event BatchExecuted(address indexed user, uint256 count);
    event OperationFailedAndRefunded(address indexed user, uint256 index, address refundTo);
    event VaultSwept(address indexed user, address indexed vault, address indexed token, uint256 amount);
    event OperationExecuted(address indexed user, uint256 index, address indexed target);
    event SweepFailed(address indexed user, address indexed vault, address indexed token);

    // ============ Initialization ============

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @notice Initialize the CARouter contract
     * @param _initialOwner Initial owner address (can upgrade)
     */
    function initialize(address _initialOwner) external initializer {
        require(_initialOwner != address(0), "CARouter: invalid owner");

        __UUPSUpgradeable_init();
        __Ownable_init();
        _transferOwnership(_initialOwner);
    }

    // ============ Vault Management ============

    /**
     * @notice Get or deploy the UserVault for a specific user.
     * @param user The address of the user.
     */
    function getOrDeployVault(address user) public returns (address vault) {
        vault = userVaults[user];
        if (vault == address(0)) {
            bytes32 salt = keccak256(abi.encodePacked(user));
            // Deploy new vault, setting this router as owner
            vault = address(new UserVault{salt: salt}(address(this)));
            userVaults[user] = vault;
            emit VaultDeployed(user, vault);
        }
    }

    /**
     * @notice Compute the deterministic vault address for a user (without deploying)
     * @param user The address of the user
     */
    function computeVaultAddress(address user) external view returns (address) {
        bytes32 salt = keccak256(abi.encodePacked(user));
        bytes32 hash = keccak256(
            abi.encodePacked(
                bytes1(0xff),
                address(this),
                salt,
                keccak256(abi.encodePacked(type(UserVault).creationCode, abi.encode(address(this))))
            )
        );
        return address(uint160(uint256(hash)));
    }

    // ============ Batch Execution ============

    /**
     * @notice Execute a batch of operations signed by the user.
     * @param batch The batch of operations.
     * @param signature The EIP-712 signature from the user.
     */
    function executeBatch(
        ChainAbstractionStructs.Batch calldata batch,
        bytes calldata signature
    ) external payable {
        address signer = _verifySignature(batch, signature);
        address vault = getOrDeployVault(signer);
        
        // ETH handling: The router might receive ETH to fund the vault for this operation
        if (msg.value > 0) {
            (bool sent, ) = vault.call{value: msg.value}("");
            require(sent, "Failed to fund vault");
        }

        bool failed = false;
        for (uint256 i = 0; i < batch.contents.length; i++) {
            ChainAbstractionStructs.Operation memory op = batch.contents[i];

            // Skip operations for other chains
            if (op.chainId != block.chainid) continue;

            // Always consume nonce to prevent replay after partial failure
            if (failed) {
                usedNonces[signer][op.nonce] = true;
                continue;
            }

            // Check nonce
            require(!usedNonces[signer][op.nonce], "Nonce already used");
            usedNonces[signer][op.nonce] = true;

            // Check deadline
            require(block.timestamp <= op.deadline, "Operation expired");

            // Execute logic via Vault
            try UserVault(payable(vault)).execute(op.target, op.data, op.value) {
                emit OperationExecuted(signer, i, op.target);
            } catch {
                // "Local Sweep" logic: If execution fails, sweep funds back
                if (op.refundTo != address(0)) {
                    try UserVault(payable(vault)).sweep(op.refundToken, op.refundTo, type(uint256).max) {
                        emit VaultSwept(signer, vault, op.refundToken, type(uint256).max);
                    } catch {
                        emit SweepFailed(signer, vault, op.refundToken);
                    }
                }

                emit OperationFailedAndRefunded(signer, i, op.refundTo);
                failed = true;
            }
        }

        emit BatchExecuted(signer, batch.contents.length);
    }

    // ============ Domain Separator ============

    /// @notice Compute the EIP-712 domain separator dynamically (includes verifyingContract)
    function DOMAIN_SEPARATOR() public view returns (bytes32) {
        return keccak256(abi.encode(
            DOMAIN_TYPEHASH,
            DOMAIN_NAME_HASH,
            DOMAIN_VERSION_HASH,
            address(this)
        ));
    }

    // ============ Internal Functions ============

    function _verifySignature(
        ChainAbstractionStructs.Batch calldata batch,
        bytes calldata signature
    ) internal view returns (address) {
        bytes32 structHash = keccak256(_encodeBatch(batch));
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", DOMAIN_SEPARATOR(), structHash));
        return ECDSA.recover(digest, signature);
    }

    function _encodeBatch(ChainAbstractionStructs.Batch calldata batch) internal pure returns (bytes memory) {
        bytes32[] memory opHashes = new bytes32[](batch.contents.length);
        for (uint256 i = 0; i < batch.contents.length; i++) {
            opHashes[i] = _hashOperation(batch.contents[i]);
        }
        
        return abi.encode(
            ChainAbstractionStructs.BATCH_TYPEHASH,
            keccak256(abi.encodePacked(opHashes))
        );
    }

    function _hashOperation(ChainAbstractionStructs.Operation memory op) internal pure returns (bytes32) {
        return keccak256(abi.encode(
            ChainAbstractionStructs.OPERATION_TYPEHASH,
            op.chainId,
            op.nonce,
            op.target,
            keccak256(op.data),
            op.value,
            op.refundTo,
            op.refundToken,
            op.deadline
        ));
    }

    /**
     * @notice Authorize upgrade (required by UUPS)
     * @dev Only owner can upgrade
     */
    function _authorizeUpgrade(address newImplementation) internal override onlyOwner {}

    // ============ UserVault Management ============

    /**
     * @notice Resets the stored UserVault address for the caller.
     * Call this if the UserVault contract logic has been upgraded, causing the
     * deterministic address to change.
     * @param tokensToSweep List of tokens to sweep from old vault before resetting (address(0) for ETH).
     */
    function resetVault(address[] calldata tokensToSweep) external {
        address oldVault = userVaults[msg.sender];
        if (oldVault != address(0)) {
            // Try to sweep each specified token
            for (uint256 i = 0; i < tokensToSweep.length; i++) {
                try UserVault(payable(oldVault)).sweep(tokensToSweep[i], msg.sender, type(uint256).max) {} catch {}
            }
        }
        delete userVaults[msg.sender];
        // The next time getOrDeployVault is called, it will re-compute and store the new address.
    }

    /**
     * @notice Allows the user to trigger a sweep on their own vault.
     * Useful for recovering stuck funds or dust.
     */
    function sweepSelf(address token, address to, uint256 amount) external {
        address vault = userVaults[msg.sender];
        require(vault != address(0), "Vault not found");
        // CARouter is the owner of UserVault, so it can call sweep
        UserVault(payable(vault)).sweep(token, to, amount);
    }
}
