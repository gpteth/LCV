// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";

import {UserWalletFactory} from "./UserWalletFactory.sol";

interface INodeManagerView {
    function hasNode(address user) external view returns (bool);
}

interface INodeManagerMigratable {
    function migrateAccount(address oldUser, address newUser) external;
}

/**
 * @title AccountManager
 * @notice 账号与推荐关系管理（注册 + 推荐树 + 集成 UserWalletFactory）
 *
 * 设计目标（MVP）：
 * - 用户注册：record referrer + 自动创建 UserWallet（如已存在则复用）
 * - 推荐树：维护 referrer + directReferrals（直推列表）
 * - 历史导入：带时间锁的批量导入（初始化阶段用）
 * - 账号迁移：管理员把 oldUser 迁移为 newUser（✅ 迁移推荐关系 + 节点；❌ 不迁移资金/债券/奖励等其他数据）
 *
 * ⚠️ 重要说明（与钱包设计一致）：
 * - UserWallet 的“owner（升级/授权管理者）”是工厂 owner（建议多签）
 * - UserWallet 的“user（业务操作者）”是注册时的 EOA
 * - 账号迁移不会自动搬运 oldUser 钱包里的资产（需要用户自行处理/或后续做迁移工具）
 */
contract AccountManager is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    /// ===========================================
    /// 数据结构
    /// ===========================================

    struct AccountInfo {
        address referrer; // 推荐人
        address wallet; // UserWallet 地址
        uint8 level; // 等级（V0~V6，MVP 先保留字段）
        bool registered; // 注册标记
    }

    /// ===========================================
    /// 状态变量
    /// ===========================================

    UserWalletFactory public walletFactory;

    mapping(address => AccountInfo) public accounts;
    mapping(address => address[]) private _directReferrals;
    /// @notice 全部注册用户列表（用于链上分红/统计遍历，B2 MVP）
    address[] private _allUsers;
    mapping(address => uint256) private _userIndexPlus1; // 0 = not exists, idx+1 otherwise

    /// @notice 节点管理合约（用于"有节点则等级最低 V1"规则）
    address public nodeManager;

    /// @notice 中心化后台调用者（用于批量注册等操作）
    address public backendCaller;

    /// @notice BondCore 合约地址（用于等级升降级调用）
    address public bondCore;

    /// @notice 等级阈值配置（USDT，18位小数）
    /// @dev V0: 默认，V1: 1000U, V2: 3000U, V3: 5000U, V4: 7000U, V5: 10000U, V6: 管理员设置
    uint256[6] public levelThresholds;  // index 0-5 对应 V1-V6 的阈值

    /// @notice 各等级的小区业绩加成（万分比），默认 V0=10000(100%), V1=11000(110%)...
    uint256[7] public levelBonusBps;  // index 0-6 对应 V0-V6

    // 历史导入时间锁
    uint256 public constant MIN_HISTORICAL_SYNC_DELAY = 1 hours;
    bool public historicalSyncLocked;
    bool public historicalSyncQueued;
    uint256 public historicalSyncEta;

    /// ===========================================
    /// 事件
    /// ===========================================

    event Registered(address indexed user, address indexed referrer, address indexed wallet);
    event AccountMigrated(address indexed oldUser, address indexed newUser, address oldWallet, address newWallet);
    event NodeManagerSet(address indexed oldNodeManager, address indexed newNodeManager);
    event ReferrerUpdated(address indexed user, address indexed oldReferrer, address indexed newReferrer);
    event LevelUpdated(address indexed user, uint8 oldLevel, uint8 newLevel, string reason);

    event HistoricalSyncQueued(uint256 eta);
    event HistoricalSyncCancelled();
    event HistoricalSyncLocked();
    event HistoricalAccountsSynced(uint256 count);
    event UserAdded(address indexed user, uint256 index);
    event BackendCallerSet(address indexed caller);
    event BatchRegistered(uint256 count);

    /// ===========================================
    /// 构造函数
    /// ===========================================

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address _walletFactory) external initializer {
        require(owner_ != address(0), "AM: zero owner");
        require(_walletFactory != address(0), "AM: zero factory");
        __Ownable_init(owner_);
        walletFactory = UserWalletFactory(_walletFactory);
        
        // 初始化等级阈值（USDT，18位小数）
        // V1: 1000U, V2: 3000U, V3: 5000U, V4: 7000U, V5: 10000U, V6: 无上限（管理员设置）
        levelThresholds[0] = 1000 * 1e18;   // V1
        levelThresholds[1] = 3000 * 1e18;   // V2
        levelThresholds[2] = 5000 * 1e18;   // V3
        levelThresholds[3] = 7000 * 1e18;   // V4
        levelThresholds[4] = 10000 * 1e18;  // V5
        levelThresholds[5] = type(uint256).max;  // V6: 只能管理员设置
        
        // 初始化等级加成（万分比）
        // V0: 100%, V1: 110%, V2: 120%, V3: 130%, V4: 140%, V5: 150%, V6: 150%（默认，可改）
        levelBonusBps[0] = 10000;  // V0: 100%
        levelBonusBps[1] = 11000;  // V1: 110%
        levelBonusBps[2] = 12000;  // V2: 120%
        levelBonusBps[3] = 13000;  // V3: 130%
        levelBonusBps[4] = 14000;  // V4: 140%
        levelBonusBps[5] = 15000;  // V5: 150%
        levelBonusBps[6] = 15000;  // V6: 150%（默认）
    }
    
    /**
     * @notice 初始化等级阈值（用于升级后的合约）
     * @dev 仅 owner 可调用，用于升级后初始化新增的状态变量
     */
    function initializeLevelThresholds() external onlyOwner {
        if (levelThresholds[0] == 0) {
            levelThresholds[0] = 1000 * 1e18;
            levelThresholds[1] = 3000 * 1e18;
            levelThresholds[2] = 5000 * 1e18;
            levelThresholds[3] = 7000 * 1e18;
            levelThresholds[4] = 10000 * 1e18;
            levelThresholds[5] = type(uint256).max;
            
            levelBonusBps[0] = 10000;
            levelBonusBps[1] = 11000;
            levelBonusBps[2] = 12000;
            levelBonusBps[3] = 13000;
            levelBonusBps[4] = 14000;
            levelBonusBps[5] = 15000;
            levelBonusBps[6] = 15000;
        }
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// ===========================================
    /// 等级管理（MVP）
    /// ===========================================

    /**
     * @notice 设置 NodeManager（用于等级下限规则）
     * @dev 只需要在系统部署/配置时设置一次即可；后续可根据升级需要调整。
     */
    function setNodeManager(address _nodeManager) external onlyOwner {
        require(_nodeManager != address(0), "AM: zero nodeManager");
        address old = nodeManager;
        nodeManager = _nodeManager;
        emit NodeManagerSet(old, _nodeManager);
    }

    function getLevel(address user) external view returns (uint8) {
        return accounts[user].level;
    }

    /**
     * @notice 管理员设置用户等级
     * @dev 规则：只要用户“有节点”，等级不会降到 V1(=1) 以下。
     */
    function setLevel(address user, uint8 newLevel) external onlyOwner {
        require(accounts[user].registered, "AM: not registered");

        uint8 oldLevel = accounts[user].level;
        uint8 finalLevel = _applyNodeFloor(user, newLevel);
        accounts[user].level = finalLevel;

        emit LevelUpdated(user, oldLevel, finalLevel, "setLevel");
    }

    /**
     * @notice 由 NodeManager 在“买节点成功后”调用：把等级提升到至少 V1
     * @dev 仅允许 nodeManager 调用（避免任何人随意改等级）
     */
    function bumpLevelToAtLeast(address user, uint8 minLevel) external {
        require(msg.sender == nodeManager && msg.sender != address(0), "AM: not nodeManager");
        require(accounts[user].registered, "AM: not registered");

        uint8 oldLevel = accounts[user].level;
        if (oldLevel >= minLevel) return;

        uint8 finalLevel = _applyNodeFloor(user, minLevel);
        accounts[user].level = finalLevel;
        emit LevelUpdated(user, oldLevel, finalLevel, "bumpLevelToAtLeast");
    }

    function _applyNodeFloor(address user, uint8 level) internal view returns (uint8) {
        address nm = nodeManager;
        if (nm != address(0)) {
            // ✅ 新规则：只要有节点，等级最低 V1（=1）
            if (level < 1 && INodeManagerView(nm).hasNode(user)) {
                return 1;
            }
        }
        return level;
    }

    /**
     * @notice 根据未到期订单本金计算应有的等级
     * @param activePrincipal 当前持有的未到期订单本金（USDT，18位小数）
     * @return level 计算得到的等级（0-5，不含V6）
     */
    function calculateLevelByPrincipal(uint256 activePrincipal) public view returns (uint8 level) {
        // 从高到低检查
        if (activePrincipal >= levelThresholds[4]) return 5;  // V5: >= 10000U
        if (activePrincipal >= levelThresholds[3]) return 4;  // V4: >= 7000U
        if (activePrincipal >= levelThresholds[2]) return 3;  // V3: >= 5000U
        if (activePrincipal >= levelThresholds[1]) return 2;  // V2: >= 3000U
        if (activePrincipal >= levelThresholds[0]) return 1;  // V1: >= 1000U
        return 0;  // V0: < 1000U
    }

    /**
     * @notice 下单时更新等级（只升不降）
     * @dev 由 BondCore 在下单成功后调用
     * @param user 用户地址
     * @param activePrincipal 当前持有的未到期订单本金（USDT，18位小数）
     */
    function updateLevelOnOrder(address user, uint256 activePrincipal) external {
        require(msg.sender == bondCore && bondCore != address(0), "AM: not bondCore");
        require(accounts[user].registered, "AM: not registered");
        
        uint8 oldLevel = accounts[user].level;
        uint8 calculatedLevel = calculateLevelByPrincipal(activePrincipal);
        
        // 只升不降（下单时）
        if (calculatedLevel > oldLevel) {
            // V6 只能管理员设置，这里最高升到 V5
            uint8 newLevel = calculatedLevel > 5 ? 5 : calculatedLevel;
            accounts[user].level = newLevel;
            emit LevelUpdated(user, oldLevel, newLevel, "orderUpgrade");
        }
    }

    /**
     * @notice 订单到期时更新等级（可降级）
     * @dev 由 BondCore 在订单到期时调用
     * @param user 用户地址
     * @param activePrincipal 当前持有的未到期订单本金（USDT，18位小数）
     */
    function updateLevelOnExpiry(address user, uint256 activePrincipal) external {
        require(msg.sender == bondCore && bondCore != address(0), "AM: not bondCore");
        require(accounts[user].registered, "AM: not registered");
        
        uint8 oldLevel = accounts[user].level;
        
        // V6 用户不自动降级（管理员设置）
        if (oldLevel == 6) return;
        
        uint8 calculatedLevel = calculateLevelByPrincipal(activePrincipal);
        
        // 应用节点保底规则：有节点的用户不会降到 V0
        uint8 newLevel = _applyNodeFloor(user, calculatedLevel);
        
        if (newLevel != oldLevel) {
            accounts[user].level = newLevel;
            emit LevelUpdated(user, oldLevel, newLevel, "expiryDowngrade");
        }
    }

    /**
     * @notice 设置 BondCore 地址
     */
    function setBondCore(address _bondCore) external onlyOwner {
        require(_bondCore != address(0), "AM: zero bondCore");
        bondCore = _bondCore;
    }

    /**
     * @notice 设置等级阈值
     * @param index 阈值索引（0-5 对应 V1-V6）
     * @param threshold 阈值金额（USDT，18位小数）
     */
    function setLevelThreshold(uint8 index, uint256 threshold) external onlyOwner {
        require(index < 6, "AM: invalid index");
        levelThresholds[index] = threshold;
    }

    /**
     * @notice 设置等级加成
     * @param level 等级（0-6）
     * @param bonusBps 加成比例（万分比，10000=100%）
     */
    function setLevelBonusBps(uint8 level, uint256 bonusBps) external onlyOwner {
        require(level <= 6, "AM: invalid level");
        levelBonusBps[level] = bonusBps;
    }

    /**
     * @notice 获取用户等级加成
     */
    function getLevelBonusBps(address user) external view returns (uint256) {
        uint8 level = accounts[user].level;
        if (level > 6) level = 6;
        return levelBonusBps[level];
    }

    /// ===========================================
    /// 注册
    /// ===========================================

    /**
     * @notice 用户注册（前端用）
     * @param referrer 推荐人（可为 0 表示无推荐人）
     */
    function register(address referrer) external returns (address wallet) 
    {
        return _register(msg.sender, referrer);
    }

    function _register(address user, address referrer) internal returns (address wallet)
    {
        require(user != address(0), "AM: zero user");//用户不能为0
        require(!accounts[user].registered, "AM: already registered");//用户已注册
        require(referrer != user, "AM: self ref");//推荐人不能是自己
        require(referrer == address(0) || accounts[referrer].registered, "AM: referrer not registered");//推荐人未注册
        require(referrer == address(0) || accounts[referrer].registered, "AM: referrer not registered");//推荐人未注册

        // 如果用户已经有钱包（比如提前通过 factory 创建过），则复用；否则创建
        wallet = walletFactory.userWallets(user);
        if (wallet == address(0))
        {
            wallet = walletFactory.createWallet(user);
        }
        //写入用户信息
        accounts[user] = AccountInfo({referrer: referrer, wallet: wallet, level: 0, registered: true});

        if (referrer != address(0))//推荐人不为0，则写入推荐关系
        {
            _directReferrals[referrer].push(user);
        }

        _addUserIfNeeded(user);
        emit Registered(user, referrer, wallet);
        return wallet;
    }

    function _addUserIfNeeded(address user) internal {
        if (_userIndexPlus1[user] != 0) return;
        _allUsers.push(user);
        _userIndexPlus1[user] = _allUsers.length;
        emit UserAdded(user, _allUsers.length - 1);
    }

    /// ===========================================
    /// 查询
    /// ===========================================

    function getReferrer(address user) external view returns (address)
    {
        return accounts[user].referrer;
    }

    /// @notice 管理员修复推荐关系（仅用于修复错误数据）
    function setReferrer(address user, address newReferrer) external onlyBackendCaller {
        require(accounts[user].registered, "AM: user not registered");
        require(newReferrer != user, "AM: self ref");
        require(newReferrer == address(0) || accounts[newReferrer].registered, "AM: referrer not registered");
        
        address oldReferrer = accounts[user].referrer;
        
        // 从旧推荐人的直推列表中移除
        if (oldReferrer != address(0)) {
            address[] storage refs = _directReferrals[oldReferrer];
            for (uint256 i = 0; i < refs.length; i++) {
                if (refs[i] == user) {
                    refs[i] = refs[refs.length - 1];
                    refs.pop();
                    break;
                }
            }
        }
        
        // 设置新推荐人
        accounts[user].referrer = newReferrer;
        
        // 添加到新推荐人的直推列表
        if (newReferrer != address(0)) {
            _directReferrals[newReferrer].push(user);
        }
        
        emit ReferrerUpdated(user, oldReferrer, newReferrer);
    }

    function getWallet(address user) external view returns (address)
    {
        return accounts[user].wallet;
    }

    function isRegistered(address user) external view returns (bool) 
    {
        return accounts[user].registered;
    }

    function getDirectReferrals(address user) external view returns (address[] memory) 
    {
        return _directReferrals[user];
    }

    /// @notice 全部注册用户数量（B2 用于链上遍历）
    function totalUsers() external view returns (uint256) {
        return _allUsers.length;
    }

    /// @notice 分页获取用户列表（B2 用于链上/脚本遍历）
    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory users) {
        require(offset < _allUsers.length, "AM: invalid offset");
        uint256 end = offset + limit;
        if (end > _allUsers.length) end = _allUsers.length;
        uint256 n = end - offset;
        users = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            users[i] = _allUsers[offset + i];
        }
    }

    /// ===========================================
    /// 历史账号导入（时间锁保护）
    /// ===========================================

    /**
     * @notice 排队历史导入（时间锁）
     * @dev 先 queue，再到 eta 后才能 sync
     */
    function queueHistoricalSync(uint256 eta) external onlyOwner {
        require(!historicalSyncLocked, "AM: sync locked");
        require(eta >= block.timestamp + MIN_HISTORICAL_SYNC_DELAY, "AM: eta too soon");

        historicalSyncQueued = true;
        historicalSyncEta = eta;
        emit HistoricalSyncQueued(eta);
    }

    function cancelHistoricalSync() external onlyOwner {
        historicalSyncQueued = false;
        historicalSyncEta = 0;
        emit HistoricalSyncCancelled();
    }

    function lockHistoricalSync() external onlyOwner {
        historicalSyncLocked = true;
        historicalSyncQueued = false;
        historicalSyncEta = 0;
        emit HistoricalSyncLocked();
    }

    /**
     * @notice 批量导入历史账号（仅初始化时）
     * @dev 要求 referrer 已经在链上注册（或 referrer=0）；否则会 revert。
     */
    function syncHistoricalAccounts(address[] calldata users, address[] calldata referrers) external onlyOwner {
        require(!historicalSyncLocked, "AM: sync locked");
        require(historicalSyncQueued, "AM: not queued");
        require(block.timestamp >= historicalSyncEta, "AM: not ready");
        require(users.length > 0, "AM: empty");
        require(users.length == referrers.length, "AM: length mismatch");
        require(users.length <= 100, "AM: too many");

        // 先批量创建钱包（factory 内部会跳过已有钱包）
        address[] memory wallets = walletFactory.batchCreateWallets(users);

        for (uint256 i = 0; i < users.length; i++) {
            address u = users[i];
            address r = referrers[i];
            require(u != address(0), "AM: zero user");
            require(r != u, "AM: self ref");
            require(r == address(0) || accounts[r].registered, "AM: referrer not registered");

            // 已注册则跳过（保持幂等）
            if (accounts[u].registered) continue;

            accounts[u] = AccountInfo({referrer: r, wallet: wallets[i], level: 0, registered: true});
            if (r != address(0)) {
                _directReferrals[r].push(u);
            }
            _addUserIfNeeded(u);
            emit Registered(u, r, wallets[i]);
        }

        emit HistoricalAccountsSynced(users.length);
    }

    /// ===========================================
    /// 账号迁移（管理员）
    /// ===========================================

    /**
     * @notice 将 oldUser 的账号“迁移”为 newUser
     * @dev 仅迁移推荐关系数据，不会自动搬运 oldUser 钱包资产。
     *
     * 迁移内容（MVP）：
     * - newUser 继承 oldUser 的 referrer
     * - oldUser 的 directReferrals 全部迁移到 newUser（并更新下级的 referrer）
     * - oldUser 的上级直推列表里，用 newUser 替换 oldUser（保持查询一致）
     * - newUser 创建/复用自己的钱包，并写入 accounts[newUser].wallet
     * - oldUser 标记为未注册（清空关键信息）
     */
    function updateAccount(address oldUser, address newUser) external onlyBackendCaller returns (address newWallet) {
        require(oldUser != address(0) && newUser != address(0), "AM: zero");
        require(oldUser != newUser, "AM: same");
        require(accounts[oldUser].registered, "AM: old not registered");
        require(!accounts[newUser].registered, "AM: new already registered");

        AccountInfo memory oldInfo = accounts[oldUser];

        // newUser wallet：复用或创建
        newWallet = walletFactory.userWallets(newUser);
        if (newWallet == address(0)) {
            newWallet = walletFactory.createWallet(newUser);
        }

        // 1) 迁移上级的 directReferrals：把 oldUser 替换成 newUser
        if (oldInfo.referrer != address(0)) {
            address[] storage parentList = _directReferrals[oldInfo.referrer];
            for (uint256 i = 0; i < parentList.length; i++) {
                if (parentList[i] == oldUser) {
                    parentList[i] = newUser;
                    break;
                }
            }
        }

        // 2) 迁移下级列表：oldUser 的直推全部归到 newUser，并修正下级 referrer
        address[] storage children = _directReferrals[oldUser];
        for (uint256 i = 0; i < children.length; i++) {
            address child = children[i];
            if (accounts[child].registered) {
                accounts[child].referrer = newUser;
            }
            _directReferrals[newUser].push(child);
        }
        delete _directReferrals[oldUser];

        // 2.5) 迁移节点（你已选择：迁移“节点份额/节点奖励归属”）
        // 注意：老平台没有 UserWallet，但新平台迁移/注册时都会有 wallet（仅作为新平台的资金接收/记账容器）。
        address nm = nodeManager;
        if (nm != address(0)) {
            INodeManagerMigratable(nm).migrateAccount(oldUser, newUser);
        }

        // 3) 写入 newUser 账号
        accounts[newUser] = AccountInfo({
            referrer: oldInfo.referrer,
            wallet: newWallet,
            // 如果迁移了节点，level 也需要遵守“有节点至少V1”的下限规则
            level: _applyNodeFloor(newUser, oldInfo.level),
            registered: true
        });

        // 4) 清空 oldUser
        delete accounts[oldUser];

        emit AccountMigrated(oldUser, newUser, oldInfo.wallet, newWallet);
        return newWallet;
    }

    /// ===========================================
    /// 中心化后台批量注册（无时间锁）
    /// ===========================================

    modifier onlyBackendCaller() {
        require(msg.sender == backendCaller || msg.sender == owner(), "AM: not backend");
        _;
    }

    /**
     * @notice 设置中心化后台调用者地址
     * @param caller 后台钱包地址（可以调用 batchRegister 等接口）
     */
    function setBackendCaller(address caller) external onlyOwner {
        backendCaller = caller;
        emit BackendCallerSet(caller);
    }

    /**
     * @notice 批量注册用户（中心化后台专用，无时间锁）
     * @dev 自动按依赖关系处理：推荐人先注册，用户后注册
     *      同一批次内的用户和推荐人会自动排序，无需手动分批
     * @param users 用户地址数组
     * @param referrers 对应的推荐人地址数组（0x0 表示无推荐人）
     */
    function batchRegister(
        address[] calldata users,
        address[] calldata referrers
    ) external onlyBackendCaller {
        require(users.length > 0, "AM: empty");
        require(users.length == referrers.length, "AM: length mismatch");
        require(users.length <= 200, "AM: too many");

        uint256 totalCount = users.length;
        uint256 registeredCount = 0;
        uint256 maxRounds = totalCount; // 最坏情况每轮只注册 1 个

        // 多轮处理，直到所有人都注册
        for (uint256 round = 0; round < maxRounds && registeredCount < totalCount; round++) {
            uint256 registeredThisRound = 0;

            for (uint256 i = 0; i < totalCount; i++) {
                address u = users[i];
                address r = referrers[i];

                // 已注册则跳过
                if (accounts[u].registered) continue;

                // 推荐人要求：0x0 或 已注册
                if (r != address(0) && !accounts[r].registered) continue;

                // 自己不能推荐自己
                require(r != u, "AM: self ref");

                // 注册用户
                address wallet = walletFactory.userWallets(u);
                if (wallet == address(0)) {
                    wallet = walletFactory.createWallet(u);
                }

                accounts[u] = AccountInfo({
                    referrer: r,
                    wallet: wallet,
                    level: 0,
                    registered: true
                });

                if (r != address(0)) {
                    _directReferrals[r].push(u);
                }

                _addUserIfNeeded(u);
                emit Registered(u, r, wallet);

                registeredThisRound++;
            }

            registeredCount += registeredThisRound;

            // 如果这一轮没有注册任何人，说明有无法解决的依赖
            if (registeredThisRound == 0 && registeredCount < totalCount) {
                revert("AM: unresolved dependency (referrer not in batch and not registered)");
            }
        }

        emit BatchRegistered(registeredCount);
    }
}


