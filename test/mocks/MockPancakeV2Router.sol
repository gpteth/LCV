// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

interface IPairLPForRouter {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function burn(address to) external returns (uint256 amount0, uint256 amount1);
}

/**
 * @notice 测试用 Pancake v2 Router（极简）
 *
 * 目的：只用于测试 LiquidityManager 的 “removeLiquidity” 路径。
 * - removeLiquidity：从调用者拿走 LP token（liquidity），然后把本合约持有的 tokenA/tokenB 转给 to。
 *
 * ⚠️ 注意：这不是真实 Router 逻辑，只是让“资金流向/权限/调用”在测试里可验证。
 */
contract MockPancakeV2Router {
    using SafeERC20 for IERC20;

    address public immutable pair; // Pair 本身就是 LP token（ERC20）

    constructor(address pair_) {
        pair = pair_;
    }

    function removeLiquidity(
        address tokenA,
        address tokenB,
        uint256 liquidity,
        uint256 amountAMin,
        uint256 amountBMin,
        address to,
        uint256
    ) external returns (uint256 amountA, uint256 amountB) {
        require(to != address(0), "MR: zero to");
        require(liquidity > 0, "MR: zero liq");

        // 校验 tokenA/tokenB 与 pair 的 token0/token1 匹配
        address t0 = IPairLPForRouter(pair).token0();
        address t1 = IPairLPForRouter(pair).token1();
        require((tokenA == t0 && tokenB == t1) || (tokenA == t1 && tokenB == t0), "MR: bad tokens");

        // 拉走 LP token（转到 pair），再调用 pair.burn(to)
        IERC20(pair).safeTransferFrom(msg.sender, pair, liquidity);
        (uint256 out0, uint256 out1) = IPairLPForRouter(pair).burn(to);

        // 映射到 amountA/amountB
        if (tokenA == t0) {
            amountA = out0;
            amountB = out1;
        } else {
            amountA = out1;
            amountB = out0;
        }

        require(amountA >= amountAMin, "MR: A < min");
        require(amountB >= amountBMin, "MR: B < min");
    }
}


