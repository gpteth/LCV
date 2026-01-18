// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {AccountManager} from "../account/AccountManager.sol";

/**
 * @title NodeManager
 * @notice 节点管理合约（重写版）
 *
 * 你最新澄清的目标：
 * - 已经存在两种“购买入口合约”：BuyNode（链上买）与 ThreeBuyNode（第三方/后台买）
 * - NodeManager 只做：
 *   1) 用户 ↔ 节点对应关系、份数管理
 *   2) 接收 LCVToken 的节点税（1.5%+1.5%）并按权重分配/累积奖励
 *   3) 用户领取奖励（打到 UserWallet）
 *
 * 对齐旧工程参考：`lcv_contract-master-contract-src/contract/src/BuyNode.sol` / `ThreeBuyNode.sol`
 *
 * 依赖关系（为什么要依赖 AccountManager）：
 * - 买节点前需要校验：用户必须已注册（isRegistered）
 * - 发奖励/领取奖励时需要定位：用户的 UserWallet 地址（getWallet）
 *
 * ⚠️ 注意（MVP 的限制）：
 * - distributeRewards 是 O(n) 遍历 holders，持有人非常多时会消耗大量 gas。
 *   后续可升级为更省 gas 的“累计池子 + 按份额 claim”的方案（你以后会学到）。
 */
contract NodeManager is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;

    /// ===========================================
    /// 类型定义
    /// ===========================================

    enum NodeType {
        SMALL,
        BIG
    }

    struct NodeConfig {
        uint256 maxSupply; // 最大供应（份数）
        uint256 totalSold; // 已售出（份数）
        uint256 rewardWeight; // 分红权重（每份的权重）
    }

    struct UserNode {
        uint256 smallShares;
        uint256 bigShares;
    }

    /// ===========================================
    /// 状态变量
    /// ===========================================

    AccountManager public accountManager;
    IERC20 public LCV;

    /// @notice 税收回调调用者（MVP：由 owner 配置，比如未来 LCVToken）
    address public taxCaller;

    /// @notice 授权的"购买入口合约"（BuyNode / ThreeBuyNode）
    mapping(address => bool) public purchaseCallers;

    /// @notice 中心化后台调用者（用于批量同步节点份数等操作）
    address public backendCaller;

    mapping(NodeType => NodeConfig) public nodeConfigs;
    mapping(address => UserNode) public userNodes;

    /// @notice 待领取奖励（LCV）- 旧的总额（保留兼容性）
    mapping(address => uint256) public pendingRewards;

    /// @notice 待领取小节点奖励（LCV）
    mapping(address => uint256) public pendingSmallRewards;

    /// @notice 待领取大节点奖励（LCV）
    mapping(address => uint256) public pendingBigRewards;

    /// @notice holders 列表（用于遍历分配）
    address[] public holders;
    mapping(address => bool) public isHolder;

    /// @notice 总权重（用于分配）
    uint256 public totalSmallWeight;
    uint256 public totalBigWeight;

    /// @notice 分配时的舍入残留（dust），留到下次分配再用
    uint256 public smallCarry;
    uint256 public bigCarry;

    /// ===========================================
    /// 事件
    /// ===========================================

    event TaxCallerSet(address indexed oldCaller, address indexed newCaller);
    event PurchaseCallerSet(address indexed caller, bool enabled);
    event BackendCallerSet(address indexed caller);

    event NodeConfigSet(uint8 indexed nodeType, uint256 maxSupply, uint256 rewardWeight);
    event NodeRecorded(address indexed caller, address indexed user, uint8 indexed nodeType, uint256 shares);

    event RewardsDistributed(uint256 bigAmount, uint256 smallAmount, uint256 holdersCount);
    event RewardsClaimed(address indexed user, address indexed wallet, uint256 amountLCV);
    event AccountNodesMigrated(
        address indexed oldUser,
        address indexed newUser,
        uint256 smallSharesMoved,
        uint256 bigSharesMoved,
        uint256 pendingRewardsMoved
    );

    /// ===========================================
    /// 构造函数
    /// ===========================================

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address _accountManager, address _lcv) external initializer {
        require(owner_ != address(0), "NM: zero owner");
        require(_accountManager != address(0), "NM: zero accountManager");
        require(_lcv != address(0), "NM: zero LCV");
        __Ownable_init(owner_);
        accountManager = AccountManager(_accountManager);
        LCV = IERC20(_lcv);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// ===========================================
    /// 管理员配置
    /// ===========================================

    function setTaxCaller(address newCaller) external onlyOwner {
        address old = taxCaller;
        taxCaller = newCaller;
        emit TaxCallerSet(old, newCaller);
    }

    function setPurchaseCaller(address caller, bool enabled) external onlyOwner {
        require(caller != address(0), "NM: zero caller");
        purchaseCallers[caller] = enabled;
        emit PurchaseCallerSet(caller, enabled);
    }

    /**
     * @notice 设置中心化后台调用者地址
     * @param caller 后台钱包地址（可以调用 recordPurchase/batchRecordPurchase）
     */
    function setBackendCaller(address caller) external onlyOwner {
        backendCaller = caller;
        emit BackendCallerSet(caller);
    }

    /// @notice 设置节点配置
    /// @param maxSupply 最大供应量，0 表示不限制
    function setNodeConfig(uint8 nodeType, uint256 maxSupply, uint256 rewardWeight) external onlyOwner {
        require(nodeType <= uint8(NodeType.BIG), "NM: bad type");
        // maxSupply = 0 表示不限制供应量
        require(rewardWeight > 0, "NM: zero weight");

        NodeType t = NodeType(nodeType);
        nodeConfigs[t].maxSupply = maxSupply;
        nodeConfigs[t].rewardWeight = rewardWeight;

        emit NodeConfigSet(nodeType, maxSupply, rewardWeight);
    }

    /// ===========================================
    /// 节点份数记录（由 BuyNode/ThreeBuyNode 调用）
    /// ===========================================

    modifier onlyPurchaseCaller() {
        require(
            purchaseCallers[msg.sender] || msg.sender == backendCaller || msg.sender == owner(),
            "NM: not purchase caller"
        );
        _;
    }

    function recordPurchase(address user, uint8 nodeType, uint256 shares) external onlyPurchaseCaller {
        _recordPurchase(msg.sender, user, nodeType, shares);
    }

    function batchRecordPurchase(address[] calldata users, uint8 nodeType, uint256[] calldata sharesList) external onlyPurchaseCaller {
        require(users.length > 0, "NM: empty");
        require(users.length == sharesList.length, "NM: length mismatch");
        require(users.length <= 100, "NM: too many");
        for (uint256 i = 0; i < users.length; i++) {
            _recordPurchase(msg.sender, users[i], nodeType, sharesList[i]);
        }
    }

    /// @notice 供 AccountManager 查询：用户是否持有任意节点（用于“等级最低 V1”规则）
    function hasNode(address user) external view returns (bool) {
        UserNode memory n = userNodes[user];
        return (n.smallShares + n.bigShares) > 0;
    }

    function _recordPurchase(address caller, address user, uint8 nodeType, uint256 shares) internal {
        require(user != address(0), "NM: zero user");
        require(nodeType <= uint8(NodeType.BIG), "NM: bad type");
        require(shares > 0, "NM: zero shares");
        require(accountManager.isRegistered(user), "NM: not registered");

        NodeType t = NodeType(nodeType);
        NodeConfig storage cfg = nodeConfigs[t];
        require(cfg.rewardWeight > 0, "NM: config not set");
        // maxSupply = 0 表示不限制；> 0 时检查是否售罄
        if (cfg.maxSupply > 0) {
            require(cfg.totalSold + shares <= cfg.maxSupply, "NM: sold out");
        }

        // 更新用户份数 + 总售出 + 总权重
        if (t == NodeType.SMALL) {
            userNodes[user].smallShares += shares;
            totalSmallWeight += shares * cfg.rewardWeight;
        } else {
            userNodes[user].bigShares += shares;
            totalBigWeight += shares * cfg.rewardWeight;
        }
        cfg.totalSold += shares;

        // holders 列表：第一次拥有节点的人加入 holders
        if (!isHolder[user]) {
            isHolder[user] = true;
            holders.push(user);
        }

        // 买节点赠送 V1（同 buyNode 规则）
        accountManager.bumpLevelToAtLeast(user, 1);

        emit NodeRecorded(caller, user, nodeType, shares);
    }

    /// ===========================================
    /// 税收奖励分配（2A：遍历 holders）
    /// ===========================================

    /**
     * @notice 分配节点税收奖励（LCV）
     * @dev 由 taxCaller 调用（MVP：先由 owner 配置；后续可改为 LCVToken 自动回调）
     */
    function distributeRewards(uint256 bigAmount, uint256 smallAmount) external {
        // taxCaller 或 owner 都可以调用
        if (taxCaller != address(0) && msg.sender != owner()) {
            require(msg.sender == taxCaller, "NM: not tax caller");
        }

        // 把上次的 carry 加回本次分配额
        bigAmount += bigCarry;
        smallAmount += smallCarry;

        require(bigAmount > 0 || smallAmount > 0, "NM: zero amount");

        // ✅ 为了避免“还没有任何持有人/权重=0”时阻塞上游（比如 Token 扣税回调），
        // 我们不再 revert，而是把金额累积到 carry，等待后续有人买节点后再分配。
        if (holders.length == 0) {
            bigCarry = bigAmount;
            smallCarry = smallAmount;
            emit RewardsDistributed(bigAmount, smallAmount, 0);
            return;
        }

        // 如果某一侧没有权重，那么那一侧不能分配（保留到 carry）
        if (bigAmount > 0 && totalBigWeight == 0) {
            bigCarry = bigAmount;
            bigAmount = 0;
        }
        if (smallAmount > 0 && totalSmallWeight == 0) {
            smallCarry = smallAmount;
            smallAmount = 0;
        }

        if (bigAmount == 0 && smallAmount == 0) {
            emit RewardsDistributed(bigCarry, smallCarry, holders.length);
            return;
        }

        // 确保合约里有足够的 LCV 余额（分配只是记账，但最终 claim 会转账）
        // 这里不强制要求 balance >= big+small（允许预先记账，后续由项目方补 LCV），
        // 但为了更安全，MVP 先要求余额足够，避免 claim 时失败。
        require(LCV.balanceOf(address(this)) >= bigAmount + smallAmount, "NM: insufficient LCV");

        uint256 bigDistributed;
        uint256 smallDistributed;

        for (uint256 i = 0; i < holders.length; i++) {
            address h = holders[i];
            UserNode memory n = userNodes[h];

            if (bigAmount > 0 && n.bigShares > 0) {
                uint256 w = n.bigShares * nodeConfigs[NodeType.BIG].rewardWeight;
                uint256 part = Math.mulDiv(bigAmount, w, totalBigWeight);
                if (part > 0) {
                    pendingRewards[h] += part;
                    pendingBigRewards[h] += part;  // ✅ 新增：分别记录大节点奖励
                    bigDistributed += part;
                }
            }

            if (smallAmount > 0 && n.smallShares > 0) {
                uint256 w2 = n.smallShares * nodeConfigs[NodeType.SMALL].rewardWeight;
                uint256 part2 = Math.mulDiv(smallAmount, w2, totalSmallWeight);
                if (part2 > 0) {
                    pendingRewards[h] += part2;
                    pendingSmallRewards[h] += part2;  // ✅ 新增：分别记录小节点奖励
                    smallDistributed += part2;
                }
            }
        }

        // 记录舍入残留，留到下次分配
        if (bigAmount > 0) bigCarry = bigAmount - bigDistributed;
        if (smallAmount > 0) smallCarry = smallAmount - smallDistributed;

        emit RewardsDistributed(bigAmount, smallAmount, holders.length);
    }

    /// ===========================================
    /// 用户领取奖励（发到 UserWallet）
    /// ===========================================

    function claimRewards() external {
        require(accountManager.isRegistered(msg.sender), "NM: not registered");

        uint256 amount = pendingRewards[msg.sender];
        require(amount > 0, "NM: no rewards");

        address wallet = accountManager.getWallet(msg.sender);
        require(wallet != address(0), "NM: no wallet");

        // ✅ 清除所有待领取奖励
        pendingRewards[msg.sender] = 0;
        pendingSmallRewards[msg.sender] = 0;
        pendingBigRewards[msg.sender] = 0;
        
        LCV.safeTransfer(wallet, amount);

        emit RewardsClaimed(msg.sender, wallet, amount);
    }

    /// ===========================================
    /// 视图函数
    /// ===========================================

    /**
     * @notice 查询用户待领取的节点奖励（区分大小节点）
     * @param user 用户地址
     * @return smallPending 小节点待领取奖励（LCV）
     * @return bigPending 大节点待领取奖励（LCV）
     * @return totalPending 总待领取奖励（LCV）
     */
    function getPendingRewards(address user) external view returns (
        uint256 smallPending,
        uint256 bigPending,
        uint256 totalPending
    ) {
        smallPending = pendingSmallRewards[user];
        bigPending = pendingBigRewards[user];
        totalPending = pendingRewards[user];
    }

    function holdersCount() external view returns (uint256) {
        return holders.length;
    }

    /**
     * @notice 分页获取 holders 列表（给 B2 的 NodeReward/脚本做链上分批计算用）
     * @param offset 起始索引
     * @param limit 获取数量
     */
    function getHolders(uint256 offset, uint256 limit) external view returns (address[] memory users) {
        require(offset < holders.length, "NM: invalid offset");
        uint256 end = offset + limit;
        if (end > holders.length) end = holders.length;
        uint256 n = end - offset;
        users = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            users[i] = holders[offset + i];
        }
    }

    /// ===========================================
    /// 账号迁移（由 AccountManager 触发）
    /// ===========================================

    /**
     * @notice 账号迁移时迁移“节点份额 + 节点待领取奖励”
     * @dev 只允许 AccountManager 调用（因为 updateAccount 是由 AM.owner 触发，但最终 msg.sender 需要是 AM 合约）
     *
     * ✅ 会迁移：
     * - userNodes[old] -> userNodes[new]
     * - pendingRewards[old] -> pendingRewards[new]
     * - holders 列表：把 old 替换为 new（避免遍历浪费 gas）
     *
     * ❌ 不会迁移：
     * - Token/资金（NodeManager 本身不持有用户资产）
     */
    function migrateAccount(address oldUser, address newUser) external {
        require(msg.sender == address(accountManager), "NM: not accountManager");
        require(oldUser != address(0) && newUser != address(0), "NM: zero user");
        require(oldUser != newUser, "NM: same user");

        UserNode memory n = userNodes[oldUser];
        uint256 p = pendingRewards[oldUser];

        // 没有任何节点/奖励就直接返回（幂等）
        if (n.smallShares == 0 && n.bigShares == 0 && p == 0) return;

        // newUser 在迁移前按业务应当是“未注册/未买节点”，但这里仍保持安全：不覆盖，只做累加
        if (n.smallShares > 0) userNodes[newUser].smallShares += n.smallShares;
        if (n.bigShares > 0) userNodes[newUser].bigShares += n.bigShares;
        delete userNodes[oldUser];

        if (p > 0) {
            pendingRewards[newUser] += p;
            pendingRewards[oldUser] = 0;
            
            // ✅ 迁移分开的奖励
            pendingSmallRewards[newUser] += pendingSmallRewards[oldUser];
            pendingBigRewards[newUser] += pendingBigRewards[oldUser];
            pendingSmallRewards[oldUser] = 0;
            pendingBigRewards[oldUser] = 0;
        }

        // holders：如果 old 是 holder，则把它替换成 new
        if (isHolder[oldUser]) {
            isHolder[oldUser] = false;
            // 如果 new 还没入 holders，则标记为 holder；并用“替换”方式写入数组
            if (!isHolder[newUser]) isHolder[newUser] = true;
            for (uint256 i = 0; i < holders.length; i++) {
                if (holders[i] == oldUser) {
                    holders[i] = newUser;
                    break;
                }
            }
        }

        emit AccountNodesMigrated(oldUser, newUser, n.smallShares, n.bigShares, p);
    }

    /// ===========================================
    /// 数据迁移函数
    /// ===========================================

    /**
     * @notice 迁移历史节点持有者到 holders 数组（修复数据）
     * @dev 仅 owner 可调用，用于修复之前未正确记录的 holders
     */
    function migrateHolders(address[] calldata users) external onlyOwner {
        for (uint256 i = 0; i < users.length; i++) {
            address user = users[i];
            UserNode memory n = userNodes[user];
            // 只有有节点份数且不在 holders 中的才添加
            if ((n.smallShares > 0 || n.bigShares > 0) && !isHolder[user]) {
                isHolder[user] = true;
                holders.push(user);
            }
        }
    }

    /**
     * @notice 强制修复 holders 数组（解决 isHolder=true 但不在数组中的情况）
     * @dev 仅 owner 可调用
     */
    function forceAddHolders(address[] calldata users) external onlyOwner {
        for (uint256 i = 0; i < users.length; i++) {
            address user = users[i];
            // 强制添加到 holders 数组（无论 isHolder 状态）
            holders.push(user);
            isHolder[user] = true;
        }
    }

    /**
     * @notice 直接设置用户的待领取奖励（用于修复数据或测试）
     * @dev 仅 owner 可调用
     */
    function setUserPendingRewards(
        address user,
        uint256 smallReward,
        uint256 bigReward
    ) external onlyOwner {
        pendingSmallRewards[user] = smallReward;
        pendingBigRewards[user] = bigReward;
        pendingRewards[user] = smallReward + bigReward;
    }

    /**
     * @notice 重置 holders 数组（修复存储损坏问题）
     * @dev 仅 owner 可调用，清空后需要重新添加持有者
     */
    function resetHolders() external onlyOwner {
        // 使用汇编直接设置数组长度为 0（避免清零巨大数组导致 gas 超限）
        assembly {
            sstore(holders.slot, 0)
        }
    }

    /**
     * @notice 修复 totalSold 统计数据
     * @dev 仅 owner 可调用，用于修复之前未正确累计的 totalSold
     */
    function fixTotalSold(uint8 nodeType, uint256 newTotalSold) external onlyOwner {
        require(nodeType <= uint8(NodeType.BIG), "NM: bad type");
        nodeConfigs[NodeType(nodeType)].totalSold = newTotalSold;
    }

    /**
     * @notice 修复用户节点份数和权重
     * @dev 仅 owner 可调用，用于修复错误的历史数据
     */
    function fixUserNode(
        address user,
        uint256 newSmallShares,
        uint256 newBigShares,
        uint256 newTotalSmallWeight,
        uint256 newTotalBigWeight
    ) external onlyOwner {
        userNodes[user].smallShares = newSmallShares;
        userNodes[user].bigShares = newBigShares;
        totalSmallWeight = newTotalSmallWeight;
        totalBigWeight = newTotalBigWeight;
    }

    /**
     * @notice 重置 carry（用于测试/修复）
     */
    function resetCarry() external onlyOwner {
        bigCarry = 0;
        smallCarry = 0;
    }
}


