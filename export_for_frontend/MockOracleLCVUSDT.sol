// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @notice 测试用 Oracle：只提供 getLCVPriceUSDT()（U/LCV，1e18）
 * @dev InteractionContract 里 oracle 使用的是 PriceOracle 类型，但只要 ABI 兼容即可。
 */
contract MockOracleLCVUSDT {
    uint256 public lcvPriceUSDT; // U/LCV, 1e18
    uint256 public ephPriceUSDT; // U/EPH, 1e18

    function setLCVPriceUSDT(uint256 p) external {
        lcvPriceUSDT = p;
    }

    function getLCVPriceUSDT() external view returns (uint256) {
        return lcvPriceUSDT;
    }

    function setEPHPriceUSDT(uint256 p) external {
        ephPriceUSDT = p;
    }

    function getEPHPriceUSDT() external view returns (uint256) {
        return ephPriceUSDT;
    }

    function getEPHAmountForU(uint256 amountU) external view returns (uint256 amountEPH) {
        require(ephPriceUSDT > 0, "MockOracle: zero eph price");
        // amountEPH = amountU / ephPrice
        return (amountU * 1e18) / ephPriceUSDT;
    }
}


