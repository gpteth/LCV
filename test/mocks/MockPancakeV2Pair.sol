// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice 测试用 Pancake v2 Pair（最小实现）
 */
contract MockPancakeV2Pair {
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

    function setReserves(uint112 r0, uint112 r1) external {
        _reserve0 = r0;
        _reserve1 = r1;
        _ts = uint32(block.timestamp);
    }

    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast) {
        return (_reserve0, _reserve1, _ts);
    }
}


