// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

/**
 * @title EphyraToken (EPH)
 * @notice 客户已在公网部署的 EPH 代币合约
 * @dev 标准 ERC20，总供应量 10 亿，一次性铸造给部署者
 * 
 * 公网地址: [待填入]
 * 测试网: 使用此合约部署
 */
contract EphyraToken is ERC20 {
    constructor(
        string memory _name,
        string memory _symbol
    ) ERC20(_name, _symbol) {
        uint256 totalSupply = 1_000_000_000 * 10**decimals();
        _mint(msg.sender, totalSupply);
    }
}

