// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/token/ERC20/ERC20Upgradeable.sol";

/**
 * @title USDTToken
 * @notice USDT 代币 - 测试用 ERC20，支持 mint
 * @dev 标准 ERC20 代币，18 位小数；UUPS 可升级
 */
contract USDTToken is Initializable, ERC20Upgradeable, OwnableUpgradeable, UUPSUpgradeable {
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address initialOwner) external initializer {
        require(initialOwner != address(0), "USDT: zero owner");
        __ERC20_init("Tether USD", "USDT");
        __Ownable_init(initialOwner);
    }

    /**
     * @notice 铸造代币
     * @param to 接收地址
     * @param amount 数量（18 位小数）
     */
    function mint(address to, uint256 amount) external {
        // 测试环境：为了安全，这里也加 owner 限制，避免任何人无限增发
        require(msg.sender == owner(), "USDT: only owner");
        _mint(to, amount);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    uint256[50] private __gap;
}

