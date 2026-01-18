// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @title MockRouterLike
 * @notice 测试用 Router：
 * - 支持 WETH() / getAmountsOut() / swapExactTokensForTokens()
 * - 行为极简：按 1:1 输出（amountOut == amountIn），方便在单测里跑通 BuyNode._exchange()
 *
 * 重要：
 * - swap 会从 msg.sender 拉入 tokenIn（需要 approve）
 * - 然后把等量 tokenOut 转给 to（Router 账户必须提前有足够 tokenOut 余额）
 */
contract MockRouterLike {
    using SafeERC20 for IERC20;

    address public immutable WETH;

    constructor(address _weth) {
        require(_weth != address(0), "MR: zero WETH");
        WETH = _weth;
    }

    function getAmountsOut(uint256 amountIn, address[] calldata path) external pure returns (uint256[] memory amounts) {
        require(path.length >= 2, "MR: bad path");
        amounts = new uint256[](path.length);
        amounts[0] = amountIn;
        // 1:1 映射
        for (uint256 i = 1; i < path.length; i++) {
            amounts[i] = amountIn;
        }
    }

    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 /*deadline*/
    ) external returns (uint256[] memory amounts) {
        require(path.length >= 2, "MR: bad path");
        require(to != address(0), "MR: zero to");
        require(amountIn >= amountOutMin, "MR: slippage");

        address tokenIn = path[0];
        address tokenOut = path[path.length - 1];

        IERC20(tokenIn).safeTransferFrom(msg.sender, address(this), amountIn);
        IERC20(tokenOut).safeTransfer(to, amountIn);

        amounts = new uint256[](path.length);
        amounts[0] = amountIn;
        for (uint256 i = 1; i < path.length; i++) {
            amounts[i] = amountIn;
        }
    }
}


