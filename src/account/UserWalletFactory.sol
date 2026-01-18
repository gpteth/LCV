// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "./UserWallet.sol";

/**
 * @title UserWalletFactory
 * @notice 用户钱包工厂合约 - 使用 UUPS + ERC1967 代理
 * @dev 为每个用户创建独立的 UserWallet 代理合约
 * 
 * 设计特点：
 * - UUPS Proxy：每个钱包都是独立的可升级代理
 * - ERC1967 标准：标准的代理实现模式
 * - 钱包注册表：记录所有创建的钱包
 * - 批量创建：支持批量创建钱包（gas优化）
 */
contract UserWalletFactory is Initializable, OwnableUpgradeable, UUPSUpgradeable
{
    /// ===========================================
    /// 状态变量
    /// ===========================================
    
    /// @notice UserWallet 实现合约地址
    address public implementation;
    
    /// @notice EPH 代币地址
    address public EPH;
    
    /// @notice LCV 代币地址
    address public LCV;
    
    /// @notice 交互合约地址
    address public interactionContract;
    
    /// @notice 用户 => 钱包地址映射
    mapping(address => address) public userWallets;
    
    /// @notice 所有创建的钱包地址列表
    address[] public allWallets;
    
    /// ===========================================
    /// 事件
    /// ===========================================
    
    event ImplementationUpdated(address indexed oldImpl, address indexed newImpl);
    event WalletCreated(address indexed user, address indexed wallet, uint256 index);
    event BatchWalletsCreated(uint256 count);
    
    /// ===========================================
    /// 构造函数
    /// ===========================================
    
    /**
     * @notice 部署工厂合约
     * @param _implementation UserWallet 实现合约地址
     * @param _EPH EPH 代币地址
     * @param _LCV LCV 代币地址
     * @param _interactionContract 交互合约地址
     */
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address _implementation,
        address _EPH,
        address _LCV,
        address _interactionContract
    ) external initializer {
        require(owner_ != address(0), "Factory: zero owner");
        require(_implementation != address(0), "Factory: zero implementation");
        require(_EPH != address(0), "Factory: zero EPH");
        require(_LCV != address(0), "Factory: zero LCV");
        require(_interactionContract != address(0), "Factory: zero interaction");

        __Ownable_init(owner_);

        implementation = _implementation;
        EPH = _EPH;
        LCV = _LCV;
        interactionContract = _interactionContract;

        emit ImplementationUpdated(address(0), _implementation);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}
    
    /// ===========================================
    /// 创建钱包
    /// ===========================================
    
    /**
     * @notice 为用户创建钱包
     * @param user 用户地址
     * @return wallet 创建的钱包地址
     */
    function createWallet(address user) external returns (address wallet) {
        require(user != address(0), "Factory: zero user");
        require(userWallets[user] == address(0), "Factory: wallet exists");
        
        // 创建 ERC1967 代理
        // 重要：UserWallet 的 owner（可升级/授权管理者）使用工厂的 owner（建议多签）
        // user 仅作为业务操作者记录在 UserWallet.user
        bytes memory initData = abi.encodeWithSelector(
            UserWallet.initialize.selector,
            owner(),
            user,
            EPH,
            LCV,
            interactionContract
        );
        
        ERC1967Proxy proxy = new ERC1967Proxy(implementation, initData);
        wallet = address(proxy);
        
        // 记录钱包
        userWallets[user] = wallet;
        allWallets.push(wallet);
        
        emit WalletCreated(user, wallet, allWallets.length - 1);
        
        return wallet;
    }
    
    /**
     * @notice 批量创建钱包
     * @param users 用户地址数组
     * @return wallets 创建的钱包地址数组
     */
    function batchCreateWallets(address[] calldata users) 
        external 
        returns (address[] memory wallets) 
    {
        require(users.length > 0, "Factory: empty users");
        require(users.length <= 100, "Factory: too many users");
        
        wallets = new address[](users.length);
        
        for (uint256 i = 0; i < users.length; i++) {
            address user = users[i];
            require(user != address(0), "Factory: zero user");
            
            // 如果钱包已存在，跳过
            if (userWallets[user] != address(0)) {
                wallets[i] = userWallets[user];
                continue;
            }
            
            // 创建代理
            bytes memory initData = abi.encodeWithSelector(
                UserWallet.initialize.selector,
                owner(),
                user,
                EPH,
                LCV,
                interactionContract
            );
            
            ERC1967Proxy proxy = new ERC1967Proxy(implementation, initData);
            address wallet = address(proxy);
            
            // 记录钱包
            userWallets[user] = wallet;
            allWallets.push(wallet);
            wallets[i] = wallet;
            
            emit WalletCreated(user, wallet, allWallets.length - 1);
        }
        
        emit BatchWalletsCreated(users.length);
        
        return wallets;
    }
    
    /// ===========================================
    /// 查询函数
    /// ===========================================
    
    /**
     * @notice 查询用户的钱包地址
     * @param user 用户地址
     * @return wallet 钱包地址（如果不存在返回 0x0）
     */
    function getWallet(address user) external view returns (address wallet) {
        return userWallets[user];
    }
    
    /**
     * @notice 检查用户是否有钱包
     * @param user 用户地址
     */
    function hasWallet(address user) external view returns (bool) {
        return userWallets[user] != address(0);
    }
    
    /**
     * @notice 查询总钱包数量
     */
    function totalWallets() external view returns (uint256) {
        return allWallets.length;
    }
    
    /**
     * @notice 分页查询钱包列表
     * @param offset 起始索引
     * @param limit 查询数量
     */
    function getWallets(uint256 offset, uint256 limit) 
        external 
        view 
        returns (address[] memory wallets) 
    {
        require(offset < allWallets.length, "Factory: invalid offset");
        
        uint256 end = offset + limit;
        if (end > allWallets.length) {
            end = allWallets.length;
        }
        
        uint256 length = end - offset;
        wallets = new address[](length);
        
        for (uint256 i = 0; i < length; i++) {
            wallets[i] = allWallets[offset + i];
        }
        
        return wallets;
    }
    
    /// ===========================================
    /// 管理员函数
    /// ===========================================
    
    /**
     * @notice 更新实现合约（影响后续创建的钱包）
     * @param newImplementation 新实现合约地址
     */
    function updateImplementation(address newImplementation) external onlyOwner {
        require(newImplementation != address(0), "Factory: zero implementation");
        require(newImplementation != implementation, "Factory: same implementation");
        
        address oldImpl = implementation;
        implementation = newImplementation;
        
        emit ImplementationUpdated(oldImpl, newImplementation);
    }
    
    /**
     * @notice 计算创建钱包的预估 gas 费用
     * @dev 用于前端估算
     */
    function estimateCreateGas() external pure returns (uint256) {
        // 预估：ERC1967 Proxy 部署 + 初始化
        // 约 80,000 - 100,000 gas
        return 100000;
    }
}

