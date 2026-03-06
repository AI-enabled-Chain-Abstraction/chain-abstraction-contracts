// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

interface IXWanToken {
    function deposit() external payable;
    function redeem(uint256 xWanAmount, uint256 duration) external;
    function finalizeRedeem(uint256 redeemIndex) external;
}

interface IXWanFarming {
    function deposit(uint256 _amount) external;
    function withdraw(uint256 _amount) external;
    function claimAll() external;
    function stakingToken() external view returns (address);
}

/**
 * @title XWanStakeHelper
 * @notice Helper contract to atomically convert WAN to xWAN and stake into farming.
 * @dev Intended to be delegatecalled by UserVault.
 */
contract XWanStakeHelper {
    using SafeERC20 for IERC20;

    /**
     * @notice Convert all WAN (native coin) balance to xWAN and stake into farming.
     * @param xWanToken Address of the XWanToken contract
     * @param farming Address of the XWanFarming contract
     */
    function stakeToFarming(address xWanToken, address farming) external {
        // 1. Convert all WAN to xWAN
        uint256 wanBalance = address(this).balance;
        require(wanBalance > 0, "No WAN to stake");

        IXWanToken(xWanToken).deposit{value: wanBalance}();

        // 2. Get xWAN balance and approve farming contract
        uint256 xWanBalance = IERC20(xWanToken).balanceOf(address(this));
        require(xWanBalance > 0, "No xWAN to stake");

        IERC20(xWanToken).forceApprove(farming, xWanBalance);

        // 3. Stake xWAN into farming
        IXWanFarming(farming).deposit(xWanBalance);
    }

    /**
     * @notice Claim all farming rewards.
     * @param farming Address of the XWanFarming contract
     */
    function claim(address farming) external {
        IXWanFarming(farming).claimAll();
    }

    /**
     * @notice Withdraw xWAN from farming and redeem back to WAN.
     * @param xWanToken Address of the XWanToken contract
     * @param farming Address of the XWanFarming contract
     * @param amount Amount of xWAN to withdraw and redeem
     * @param redeemDuration Vesting duration for redeem (0 for instant with penalty)
     */
    function unstakeAndRedeem(
        address xWanToken,
        address farming,
        uint256 amount,
        uint256 redeemDuration
    ) external {
        require(amount > 0, "Amount must be greater than 0");

        // 1. Withdraw xWAN from farming
        IXWanFarming(farming).withdraw(amount);

        // 2. Redeem xWAN back to WAN
        IXWanToken(xWanToken).redeem(amount, redeemDuration);
    }

    /**
     * @notice Finalize a vested redeem to withdraw WAN after vesting period ends.
     * @param xWanToken Address of the XWanToken contract
     * @param redeemIndex Index of the redeem entry to finalize
     */
    function finalizeRedeem(address xWanToken, uint256 redeemIndex) external {
        IXWanToken(xWanToken).finalizeRedeem(redeemIndex);
    }
}
