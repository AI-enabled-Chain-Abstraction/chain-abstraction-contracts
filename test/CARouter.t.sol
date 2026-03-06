// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {CARouter} from "../src/CARouter.sol";
import {UserVault} from "../src/UserVault.sol";
import {ChainAbstractionStructs} from "../src/libraries/ChainAbstractionStructs.sol";

/// @dev Mock ERC20 for testing
contract MockERC20 {
    string public name = "MockToken";
    string public symbol = "MTK";
    uint8 public decimals = 18;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    function mint(address to, uint256 amount) external {
        balanceOf[to] += amount;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        require(balanceOf[msg.sender] >= amount, "insufficient");
        balanceOf[msg.sender] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        require(balanceOf[from] >= amount, "insufficient");
        require(allowance[from][msg.sender] >= amount, "no allowance");
        allowance[from][msg.sender] -= amount;
        balanceOf[from] -= amount;
        balanceOf[to] += amount;
        return true;
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        allowance[msg.sender][spender] = amount;
        return true;
    }
}

/// @dev Mock target contract for testing execute
contract MockTarget {
    uint256 public lastValue;

    function doSomething(uint256 val) external payable {
        lastValue = val;
    }

    function failAlways() external pure {
        revert("MockTarget: always fails");
    }

    receive() external payable {}
}

contract CARouterTest is Test {
    CARouter public routerImpl;
    CARouter public router;
    MockERC20 public token;
    MockTarget public target;

    uint256 internal signerPk;
    address internal signer;
    address internal relayer;
    address internal owner;

    // EIP-712 domain constants (must match CARouter)
    bytes32 constant DOMAIN_TYPE_HASH = keccak256(
        "EIP712Domain(string name,string version,address verifyingContract)"
    );

    function setUp() public {
        owner = address(this);
        
        // Deploy implementation
        routerImpl = new CARouter();
        
        // Deploy proxy with initialization
        bytes memory initData = abi.encodeWithSelector(CARouter.initialize.selector, owner);
        ERC1967Proxy proxy = new ERC1967Proxy(address(routerImpl), initData);
        router = CARouter(address(proxy));
        
        token = new MockERC20();
        target = new MockTarget();

        signerPk = 0xA11CE;
        signer = vm.addr(signerPk);
        relayer = makeAddr("relayer");

        vm.deal(relayer, 100 ether);
        vm.deal(signer, 100 ether);
    }

    // ========== Initialization ==========

    function test_initialize() public view {
        assertEq(router.owner(), owner);
    }

    function test_initialize_cannotReinitialize() public {
        vm.expectRevert();
        router.initialize(address(0x123));
    }

    // ========== Vault Deployment ==========

    function test_deployVault() public {
        address vault = router.getOrDeployVault(signer);
        assertTrue(vault != address(0));
        assertEq(router.userVaults(signer), vault);
    }

    function test_deployVault_idempotent() public {
        address vault1 = router.getOrDeployVault(signer);
        address vault2 = router.getOrDeployVault(signer);
        assertEq(vault1, vault2);
    }

    function test_vault_owner_is_router() public {
        address vault = router.getOrDeployVault(signer);
        assertEq(UserVault(payable(vault)).owner(), address(router));
    }

    function test_computeVaultAddress() public {
        address predicted = router.computeVaultAddress(signer);
        address actual = router.getOrDeployVault(signer);
        assertEq(predicted, actual);
    }

    // ========== EIP-712 Signing & Batch Execution ==========

    function test_executeBatch_singleOp() public {
        // Build a single operation: call target.doSomething(42)
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 42),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        vm.prank(relayer);
        router.executeBatch(batch, signature);

        assertEq(target.lastValue(), 42);
        // Nonce should be used
        assertTrue(router.usedNonces(signer, 0));
    }

    function test_executeBatch_withETH() public {
        // Operation sends 1 ether to target
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 99),
            value: 1 ether,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        // Relayer sends ETH along with the call to fund the vault
        vm.prank(relayer);
        router.executeBatch{value: 1 ether}(batch, signature);

        assertEq(target.lastValue(), 99);
        assertEq(address(target).balance, 1 ether);
    }

    function test_executeBatch_multipleOps() public {
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](2);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 10),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });
        ops[1] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 1,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 20),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        vm.prank(relayer);
        router.executeBatch(batch, signature);

        // Last op sets value to 20
        assertEq(target.lastValue(), 20);
        assertTrue(router.usedNonces(signer, 0));
        assertTrue(router.usedNonces(signer, 1));
    }

    function test_executeBatch_skipsOtherChain() public {
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: 999999, // wrong chain
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 42),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        vm.prank(relayer);
        router.executeBatch(batch, signature);

        // Target should not have been called
        assertEq(target.lastValue(), 0);
        // Nonce should NOT be used (skipped)
        assertFalse(router.usedNonces(signer, 0));
    }

    // ========== Replay Protection ==========

    function test_executeBatch_replayReverts() public {
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 42),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        vm.prank(relayer);
        router.executeBatch(batch, signature);

        // Replay should revert
        vm.prank(relayer);
        vm.expectRevert("Nonce already used");
        router.executeBatch(batch, signature);
    }

    // ========== Deadline ==========

    function test_executeBatch_expiredReverts() public {
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.doSomething.selector, 42),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp - 1 // already expired
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        vm.prank(relayer);
        vm.expectRevert("Operation expired");
        router.executeBatch(batch, signature);
    }

    // ========== Local Sweep (Failed Op Refund) ==========

    function test_executeBatch_failedOpSweepsETH() public {
        // Op that will fail, with ETH in vault
        ChainAbstractionStructs.Operation[] memory ops = new ChainAbstractionStructs.Operation[](1);
        ops[0] = ChainAbstractionStructs.Operation({
            chainId: block.chainid,
            nonce: 0,
            target: address(target),
            data: abi.encodeWithSelector(MockTarget.failAlways.selector),
            value: 0,
            refundTo: signer,
            refundToken: address(0),
            deadline: block.timestamp + 1 hours
        });

        ChainAbstractionStructs.Batch memory batch = ChainAbstractionStructs.Batch({
            contents: ops
        });

        bytes memory signature = _signBatch(batch, signerPk);

        // Fund via msg.value
        uint256 signerBalBefore = signer.balance;
        vm.prank(relayer);
        router.executeBatch{value: 2 ether}(batch, signature);

        // Signer should have received the swept ETH
        assertEq(signer.balance, signerBalBefore + 2 ether);
    }

    // ========== Helpers ==========

    function _signBatch(
        ChainAbstractionStructs.Batch memory batch,
        uint256 pk
    ) internal view returns (bytes memory) {
        bytes32 structHash = _hashBatch(batch);
        bytes32 domainSeparator = _domainSeparator();
        bytes32 digest = keccak256(abi.encodePacked("\x19\x01", domainSeparator, structHash));
        (uint8 v, bytes32 r, bytes32 s) = vm.sign(pk, digest);
        return abi.encodePacked(r, s, v);
    }

    function _hashBatch(ChainAbstractionStructs.Batch memory batch) internal pure returns (bytes32) {
        bytes32[] memory opHashes = new bytes32[](batch.contents.length);
        for (uint256 i = 0; i < batch.contents.length; i++) {
            opHashes[i] = _hashOp(batch.contents[i]);
        }
        return keccak256(abi.encode(
            ChainAbstractionStructs.BATCH_TYPEHASH,
            keccak256(abi.encodePacked(opHashes))
        ));
    }

    function _hashOp(ChainAbstractionStructs.Operation memory op) internal pure returns (bytes32) {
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

    function _domainSeparator() internal view returns (bytes32) {
        return keccak256(abi.encode(
            DOMAIN_TYPE_HASH,
            keccak256(bytes("CARouter")),
            keccak256(bytes("1.0.0")),
            address(router)
        ));
    }
}
