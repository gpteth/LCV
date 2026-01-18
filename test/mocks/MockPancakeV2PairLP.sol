// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

/**
 * @notice 测试用 Pancake v2 Pair（带 LP token ERC20 + reserves + burn）
 *
 * 目标：让 LiquidityManager 能“像真实环境那样”：
 * - 用 pair.getReserves() 估算撤 LP 的数量
 * - Router 把 LP token 转给 pair 后，pair.burn(to) 按比例返还 token0/token1
 *
 * ⚠️ 这是简化 mock，不含手续费、price oracle、mint 逻辑等。
 */
contract MockPancakeV2PairLP is ERC20 {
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

    /// @notice 测试辅助：直接 mint LP token（不校验注入比例）
    function mintLP(address to, uint256 liquidity) external {
        _mint(to, liquidity);
    }

    /**
     * @notice 模拟 UniswapV2Pair.burn(to)
     * @dev 真实逻辑里：router 先把 LP token 转到 pair，再调用 burn；burn 会烧掉 pair 自己持有的 LP
     */
    function burn(address to) external returns (uint256 amount0, uint256 amount1) {
        require(to != address(0), "Pair: zero to");
        uint256 liquidity = balanceOf(address(this));
        require(liquidity > 0, "Pair: no liquidity");

        uint256 _totalSupply = totalSupply();
        require(_totalSupply > 0, "Pair: zero supply");

        // 用 reserves 计算赎回数量
        amount0 = (liquidity * uint256(_reserve0)) / _totalSupply;
        amount1 = (liquidity * uint256(_reserve1)) / _totalSupply;
        require(amount0 > 0 || amount1 > 0, "Pair: zero out");

        _burn(address(this), liquidity);

        if (amount0 > 0) IERC20(token0).safeTransfer(to, amount0);
        if (amount1 > 0) IERC20(token1).safeTransfer(to, amount1);

        // 更新 reserves（简化：直接 sync 到当前余额）
        _reserve0 = uint112(IERC20(token0).balanceOf(address(this)));
        _reserve1 = uint112(IERC20(token1).balanceOf(address(this)));
        _ts = uint32(block.timestamp);
    }
}


