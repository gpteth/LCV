// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @notice 全功能测试 Pair：
 * - 既是 LP token（ERC20）
 * - 支持 getReserves/token0/token1/sync
 * - 支持 swap（恒定乘积，忽略手续费）
 * - 支持 burn（按 LP 占比赎回两种币）
 *
 * 用途：给 smoke script 提供一个“同一个 Pair 同时满足 InteractionContract.swap + LiquidityManager.removeLiquidity”。
 */
contract MockPancakeV2PairFull is ERC20 {
    using SafeERC20 for IERC20;

    address public token0;
    address public token1;

    uint112 private _reserve0;
    uint112 private _reserve1;
    uint32 private _ts;

    constructor(address _token0, address _token1) ERC20("LP", "LP") {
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

    /// @notice 测试辅助：直接 mint LP token（不校验比例）
    function mintLP(address to, uint256 liquidity) external {
        _mint(to, liquidity);
    }

    /**
     * @notice swap（忽略手续费）
     * @dev 通过余额差计算 amountIn，并用恒定乘积验证 amountOut 合法。
     */
    function swap(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata) external {
        require(to != address(0), "Pair: zero to");
        require((amount0Out == 0) != (amount1Out == 0), "Pair: one out");

        uint256 r0 = uint256(_reserve0);
        uint256 r1 = uint256(_reserve1);
        require(r0 > 0 && r1 > 0, "Pair: no liquidity");

        if (amount0Out > 0) {
            // token0 out, token1 in
            IERC20(token0).safeTransfer(to, amount0Out);
            uint256 bal1 = IERC20(token1).balanceOf(address(this));
            uint256 amount1In = bal1 - r1;
            require(amount1In > 0, "Pair: no in");

            uint256 k = r0 * r1;
            uint256 newR1 = r1 + amount1In;
            uint256 newR0 = k / newR1;
            uint256 expectedOut = r0 - newR0;
            require(expectedOut == amount0Out, "Pair: bad out");

            _reserve0 = uint112(newR0);
            _reserve1 = uint112(newR1);
        } else {
            // token1 out, token0 in
            IERC20(token1).safeTransfer(to, amount1Out);
            uint256 bal0 = IERC20(token0).balanceOf(address(this));
            uint256 amount0In = bal0 - r0;
            require(amount0In > 0, "Pair: no in");

            uint256 k = r0 * r1;
            uint256 newR0 = r0 + amount0In;
            uint256 newR1 = k / newR0;
            uint256 expectedOut = r1 - newR1;
            require(expectedOut == amount1Out, "Pair: bad out");

            _reserve0 = uint112(newR0);
            _reserve1 = uint112(newR1);
        }

        _ts = uint32(block.timestamp);
    }

    /**
     * @notice burn：按 LP 占比赎回两种币
     * @dev Router 会先把 LP token 转到 Pair 自己，然后调用 burn(to)
     */
    function burn(address to) external returns (uint256 amount0, uint256 amount1) {
        require(to != address(0), "Pair: zero to");
        uint256 liquidity = balanceOf(address(this));
        require(liquidity > 0, "Pair: no lp");
        uint256 _totalSupply = totalSupply();
        require(_totalSupply > 0, "Pair: zero supply");

        amount0 = (liquidity * uint256(_reserve0)) / _totalSupply;
        amount1 = (liquidity * uint256(_reserve1)) / _totalSupply;
        require(amount0 > 0 || amount1 > 0, "Pair: zero out");

        _burn(address(this), liquidity);
        if (amount0 > 0) IERC20(token0).safeTransfer(to, amount0);
        if (amount1 > 0) IERC20(token1).safeTransfer(to, amount1);

        // 更新 reserves
        _reserve0 = uint112(IERC20(token0).balanceOf(address(this)));
        _reserve1 = uint112(IERC20(token1).balanceOf(address(this)));
        _ts = uint32(block.timestamp);
    }
}


