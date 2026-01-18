// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice 测试用 Pancake v3 Pool（最小实现）
 * @dev 只实现 PriceOracle 用到的：slot0/fee/token0/token1
 */
contract MockPancakeV3Pool {
    address public token0;
    address public token1;
    uint24 public fee;

    uint160 private _sqrtPriceX96;

    constructor(address _token0, address _token1, uint24 _fee, uint160 sqrtPriceX96) {
        token0 = _token0;
        token1 = _token1;
        fee = _fee;
        _sqrtPriceX96 = sqrtPriceX96;
    }

    function setSqrtPriceX96(uint160 v) external {
        _sqrtPriceX96 = v;
    }

    function slot0()
        external
        view
        returns (
            uint160 sqrtPriceX96,
            int24 tick,
            uint16 observationIndex,
            uint16 observationCardinality,
            uint16 observationCardinalityNext,
            uint8 feeProtocol,
            bool unlocked
        )
    {
        return (_sqrtPriceX96, 0, 0, 0, 0, 0, true);
    }
}


