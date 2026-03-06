// SPDX-License-Identifier: MIT
pragma solidity ^0.8.23;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

interface IBridge {
    function bridgeOut(
        address token,
        address to,
        uint256 amount,
        uint256 toChainId
    ) external payable;
}

interface ISwapRouter {
    struct ExactInputSingleParams {
        address tokenIn;
        address tokenOut;
        uint24 fee;
        address recipient;
        uint256 deadline;
        uint256 amountIn;
        uint256 amountOutMinimum;
        uint160 sqrtPriceLimitX96;
    }
    function exactInputSingle(ExactInputSingleParams calldata params) external payable returns (uint256 amountOut);
}

/**
 * @title SwapAndBridgeHelper
 * @notice Helper contract to atomically swap tokens and bridge the result.
 * @dev Intended to be delegatecalled by UserVault.
 */
contract SwapAndBridgeHelper {
    using SafeERC20 for IERC20;

    /**
     * @notice Swap tokenIn for tokenOut, then bridge ALL tokenOut to destination chain.
     * @param router Uniswap V3 Router address
     * @param bridge Bridge contract address
     * @param tokenIn Token to swap from
     * @param tokenOut Token to swap to (and bridge)
     * @param amountIn Amount of tokenIn to swap
     * @param minAmountOut Minimum amount of tokenOut to receive
     * @param poolFee Uniswap V3 pool fee tier (e.g., 500, 3000, 10000)
     * @param deadline Transaction deadline timestamp
     * @param toChainId Destination chain ID
     * @param receiver Recipient address on destination chain
     */
    function swapAndBridge(
        address router,
        address bridge,
        address tokenIn,
        address tokenOut,
        uint256 amountIn,
        uint256 minAmountOut,
        uint24 poolFee,
        uint256 deadline,
        uint256 toChainId,
        address receiver
    ) external {
        // 1. Approve Router to spend tokenIn
        // Note: address(this) is the UserVault
        IERC20(tokenIn).forceApprove(router, amountIn);

        // 2. Execute Swap
        ISwapRouter.ExactInputSingleParams memory params = ISwapRouter.ExactInputSingleParams({
            tokenIn: tokenIn,
            tokenOut: tokenOut,
            fee: poolFee,
            recipient: address(this), // Send back to UserVault
            deadline: deadline,
            amountIn: amountIn,
            amountOutMinimum: minAmountOut,
            sqrtPriceLimitX96: 0
        });

        ISwapRouter(router).exactInputSingle(params);

        // 3. Get full balance of tokenOut
        uint256 amountToBridge = IERC20(tokenOut).balanceOf(address(this));
        require(amountToBridge > 0, "No tokens to bridge");

        // 4. Approve Bridge
        IERC20(tokenOut).forceApprove(bridge, amountToBridge);

        // 5. Execute Bridge
        IBridge(bridge).bridgeOut(tokenOut, receiver, amountToBridge, toChainId);
    }
}
