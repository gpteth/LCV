// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @notice 简化版 v2 Pair（忽略手续费），用于本地测试 InteractionContract 的买入逻辑
 * - 通过 token 余额差计算 amountIn
 * - 用恒定乘积公式计算 amountOut 并更新 reserves
 */
contract MockV2PairSwap {
    using SafeERC20 for IERC20;

    address public token0;
    address public token1;

    uint112 private _reserve0;
    uint112 private _reserve1;
    uint32 private _ts;

    constructor(address _token0, address _token1) {
        token0 = _token0;
        token1 = _token1;
        _ts = uint32(block.timestamp);
    }

    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast) {
        return (_reserve0, _reserve1, _ts);
    }

    function sync() external {
        _reserve0 = uint112(IERC20(token0).balanceOf(address(this)));
        _reserve1 = uint112(IERC20(token1).balanceOf(address(this)));
        _ts = uint32(block.timestamp);
    }

    function swap(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata) external {
        require(to != address(0), "MockPair: zero to");
        require((amount0Out == 0) != (amount1Out == 0), "MockPair: one out");

        uint256 r0 = uint256(_reserve0);
        uint256 r1 = uint256(_reserve1);
        require(r0 > 0 && r1 > 0, "MockPair: no liquidity");

        if (amount0Out > 0) {
            // token0 out, token1 in
            IERC20(token0).safeTransfer(to, amount0Out);
            uint256 bal1 = IERC20(token1).balanceOf(address(this));
            uint256 amount1In = bal1 - r1;
            require(amount1In > 0, "MockPair: no in");

            // 恒定乘积：k = r0*r1
            uint256 k = r0 * r1;
            uint256 newR1 = r1 + amount1In;
            uint256 newR0 = k / newR1;
            uint256 expectedOut = r0 - newR0;
            // ✅ 修复：允许 1% 的取整误差
            require(amount0Out <= expectedOut * 101 / 100 && amount0Out >= expectedOut * 99 / 100, "MockPair: bad out");

            _reserve0 = uint112(r0 - amount0Out);
            _reserve1 = uint112(newR1);
        } else {
            // token1 out, token0 in
            IERC20(token1).safeTransfer(to, amount1Out);
            uint256 bal0 = IERC20(token0).balanceOf(address(this));
            uint256 amount0In = bal0 - r0;
            require(amount0In > 0, "MockPair: no in");

            uint256 k = r0 * r1;
            uint256 newR0 = r0 + amount0In;
            uint256 newR1 = k / newR0;
            uint256 expectedOut = r1 - newR1;
            // ✅ 修复：允许 1% 的取整误差
            require(amount1Out <= expectedOut * 101 / 100 && amount1Out >= expectedOut * 99 / 100, "MockPair: bad out");

            _reserve0 = uint112(newR0);
            _reserve1 = uint112(r1 - amount1Out);
        }

        _ts = uint32(block.timestamp);
    }
}


