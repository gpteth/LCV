// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";

/**
 * @title Treasury
 * @notice 国库合约 - 接收项目收入并管理资金
 * @dev 简单的多签地址包装，建议使用 Gnosis Safe
 * 
 * 功能：
 * 1. 接收 EPH/LCV 等代币
 * 2. 提取代币到指定地址
 * 3. 提取原生代币（BNB）
 * 4. 所有操作需要 owner 权限（应该是多签）
 */
contract Treasury is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address _owner) external initializer {
        require(_owner != address(0), "Treasury: zero address");
        __Ownable_init(_owner);
    }
    
    /// ===========================================
    /// 事件
    /// ===========================================
    
    event TokenWithdrawn(address indexed token, address indexed to, uint256 amount);
    event NativeWithdrawn(address indexed to, uint256 amount);
    event TokenReceived(address indexed token, address indexed from, uint256 amount);
    event NativeReceived(address indexed from, uint256 amount);
    
    /// ===========================================
    /// 修饰器
    /// ===========================================
    
    function _authorizeUpgrade(address) internal override onlyOwner {}
    
    /// ===========================================
    /// 接收函数
    /// ===========================================
    
    /**
     * @notice 接收原生代币（BNB）
     */
    receive() external payable {
        // 仅记录“收到原生币”，避免与 withdraw 事件语义混淆
        emit NativeReceived(msg.sender, msg.value);
    }

    /**
     * @notice 存入 ERC20 代币到国库（需要用户先 approve）
     * @dev 任何人都可以把代币存入国库，国库只负责保管；提取必须 owner。
     * @param token 代币地址
     * @param amount 存入数量
     */
    function depositToken(address token, uint256 amount) external {
        require(token != address(0), "Treasury: zero token");
        require(amount > 0, "Treasury: zero amount");

        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);
        emit TokenReceived(token, msg.sender, amount);
    }
    
    /// ===========================================
    /// 提取函数
    /// ===========================================
    
    /**
     * @notice 提取 ERC20 代币
     * @param token 代币地址
     * @param to 接收地址
     * @param amount 提取数量
     */
    function withdrawToken(
        address token,
        address to,
        uint256 amount
    ) external onlyOwner {
        require(token != address(0), "Treasury: zero token");
        require(to != address(0), "Treasury: zero to");
        require(amount > 0, "Treasury: zero amount");
        
        IERC20(token).safeTransfer(to, amount);
        
        emit TokenWithdrawn(token, to, amount);
    }
    
    /**
     * @notice 批量提取 ERC20 代币
     * @param tokens 代币地址数组
     * @param to 接收地址
     * @param amounts 对应的提取数量数组
     */
    function batchWithdrawTokens(
        address[] calldata tokens,
        address to,
        uint256[] calldata amounts
    ) external onlyOwner {
        require(tokens.length == amounts.length, "Treasury: length mismatch");
        require(to != address(0), "Treasury: zero to");
        
        for (uint256 i = 0; i < tokens.length; i++) {
            require(tokens[i] != address(0), "Treasury: zero token");
            require(amounts[i] > 0, "Treasury: zero amount");
            
            IERC20(tokens[i]).safeTransfer(to, amounts[i]);
            emit TokenWithdrawn(tokens[i], to, amounts[i]);
        }
    }
    
    /**
     * @notice 提取原生代币（BNB）
     * @param to 接收地址
     * @param amount 提取数量
     */
    function withdrawNative(address payable to, uint256 amount) external onlyOwner {
        require(to != address(0), "Treasury: zero to");
        require(amount > 0, "Treasury: zero amount");
        require(address(this).balance >= amount, "Treasury: insufficient balance");
        
        (bool success, ) = to.call{value: amount}("");
        require(success, "Treasury: transfer failed");
        
        emit NativeWithdrawn(to, amount);
    }
    
    /**
     * @notice 提取全部原生代币（BNB）
     * @param to 接收地址
     */
    function withdrawAllNative(address payable to) external onlyOwner {
        require(to != address(0), "Treasury: zero to");
        uint256 balance = address(this).balance;
        require(balance > 0, "Treasury: zero balance");
        
        (bool success, ) = to.call{value: balance}("");
        require(success, "Treasury: transfer failed");
        
        emit NativeWithdrawn(to, balance);
    }
    
    /// ===========================================
    /// 查询函数
    /// ===========================================
    
    /**
     * @notice 查询代币余额
     * @param token 代币地址
     */
    function tokenBalance(address token) external view returns (uint256) {
        return IERC20(token).balanceOf(address(this));
    }
    
    /**
     * @notice 查询原生代币余额（BNB）
     */
    function nativeBalance() external view returns (uint256) {
        return address(this).balance;
    }
    
    uint256[50] private __gap;
}

