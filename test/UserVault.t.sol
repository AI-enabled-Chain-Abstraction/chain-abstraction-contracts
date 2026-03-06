// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {Test} from "forge-std/Test.sol";
import {UserVault} from "../src/UserVault.sol";

/// @dev Mock ERC20 for testing sweep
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
    uint256 public value;

    function setValue(uint256 _value) external payable {
        value = _value;
    }

    function failAlways() external pure {
        revert("MockTarget: always fails");
    }

    receive() external payable {}
}

contract UserVaultTest is Test {
    UserVault public vault;
    MockERC20 public token;
    MockTarget public target;
    address public owner;
    address public user;

    function setUp() public {
        owner = address(this);
        user = makeAddr("user");
        vault = new UserVault(owner);
        token = new MockERC20();
        target = new MockTarget();
    }

    // ========== Construction ==========

    function test_owner() public view {
        assertEq(vault.owner(), owner);
    }

    // ========== Execute ==========

    function test_execute_success() public {
        bytes memory data = abi.encodeWithSelector(MockTarget.setValue.selector, 42);
        vault.execute(address(target), data, 0);
        assertEq(target.value(), 42);
    }

    function test_execute_with_value() public {
        // Fund the vault
        vm.deal(address(vault), 1 ether);

        bytes memory data = abi.encodeWithSelector(MockTarget.setValue.selector, 99);
        vault.execute(address(target), data, 0.5 ether);

        assertEq(target.value(), 99);
        assertEq(address(vault).balance, 0.5 ether);
        assertEq(address(target).balance, 0.5 ether);
    }

    function test_execute_reverts_on_failure() public {
        bytes memory data = abi.encodeWithSelector(MockTarget.failAlways.selector);
        vm.expectRevert("MockTarget: always fails");
        vault.execute(address(target), data, 0);
    }

    function test_execute_reverts_insufficient_eth() public {
        bytes memory data = abi.encodeWithSelector(MockTarget.setValue.selector, 1);
        vm.expectRevert("Insufficient ETH balance");
        vault.execute(address(target), data, 1 ether);
    }

    function test_execute_onlyOwner() public {
        bytes memory data = abi.encodeWithSelector(MockTarget.setValue.selector, 1);
        vm.prank(user);
        vm.expectRevert();
        vault.execute(address(target), data, 0);
    }

    // ========== Sweep ETH ==========

    function test_sweep_eth() public {
        vm.deal(address(vault), 2 ether);
        vault.sweep(address(0), user, 1 ether);
        assertEq(user.balance, 1 ether);
        assertEq(address(vault).balance, 1 ether);
    }

    function test_sweep_eth_max() public {
        vm.deal(address(vault), 3 ether);
        vault.sweep(address(0), user, type(uint256).max);
        assertEq(user.balance, 3 ether);
        assertEq(address(vault).balance, 0);
    }

    function test_sweep_eth_insufficient() public {
        vm.deal(address(vault), 0.5 ether);
        vm.expectRevert("Insufficient ETH balance");
        vault.sweep(address(0), user, 1 ether);
    }

    // ========== Sweep ERC20 ==========

    function test_sweep_erc20() public {
        token.mint(address(vault), 1000e18);
        vault.sweep(address(token), user, 500e18);
        assertEq(token.balanceOf(user), 500e18);
        assertEq(token.balanceOf(address(vault)), 500e18);
    }

    function test_sweep_erc20_max() public {
        token.mint(address(vault), 777e18);
        vault.sweep(address(token), user, type(uint256).max);
        assertEq(token.balanceOf(user), 777e18);
        assertEq(token.balanceOf(address(vault)), 0);
    }

    function test_sweep_onlyOwner() public {
        vm.deal(address(vault), 1 ether);
        vm.prank(user);
        vm.expectRevert();
        vault.sweep(address(0), user, 1 ether);
    }

    // ========== Receive ==========

    function test_receive_eth() public {
        vm.deal(user, 1 ether);
        vm.prank(user);
        (bool ok, ) = address(vault).call{value: 1 ether}("");
        assertTrue(ok);
        assertEq(address(vault).balance, 1 ether);
    }
}
