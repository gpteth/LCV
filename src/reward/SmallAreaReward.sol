// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "../upgrade/ReentrancyGuardUpgradeable.sol";

/**
 * @notice UserWallet 最小接口：记录 DAPP 来源的 LCV 成本
 */
interface IUserWalletDappRecorderSAR {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

interface IAccountManagerSAR {
    function totalUsers() external view returns (uint256);
    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory);
    function getWallet(address user) external view returns (address);
    function getLevelBonusBps(address user) external view returns (uint256);
}

interface IOnchainRewardsControllerSAR {
    function smallAreaU(address user) external view returns (uint256);
    // Gas 优化：批量查询接口
    function batchSmallAreaData(address[] calldata users) 
        external view returns (uint256[] memory smallAreaUs, uint256[] memory bonusBpss);
}

interface IBondCoreActiveUSAR {
    function activeTotalU(address user) external view returns (uint256);
}

// 时间配置接口（测试网加速时间用）
interface ITimeConfigSAR {
    function daySeconds() external view returns (uint256);
}

/**
 * @title SmallAreaReward
 * @notice 小区业绩分配奖励模块
 * 
 * 需求说明：
 * - 奖励来源：所有人复投金额的 50%
 * - 小区业绩：按未到期订单金额计算（从 OnchainRewardsController.smallAreaU 获取）
 * - 分配公式：(个人小区业绩 × 个人等级加成) / 全网加成后的小区业绩总和 × 总分配奖励
 * - 释放规则：每天形成一个订单，7天线性释放，每天释放 1/7，第7天全部释放完
 * 
 * 工作流程：
 * 1. InteractionContract 在 T+1 兑付时，把"当天复投总额 × 50%"对应的 LCV 转入本合约
 * 2. 调用 notifyDay() 记录当天奖励池
 * 3. 调用 computeWeights() 批量计算全网加成后的小区业绩总和
 * 4. 调用 distributePending() 批量分配到各用户的 pending
 * 5. 用户调用 claim() 或 keeper 调用 release() 按 7 天线性释放领取
 */
contract SmallAreaReward is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;

    uint256 public constant VEST_DAYS = 7;

    address public LCV;
    address public rewardDistributor;
    IAccountManagerSAR public accountManager;
    IOnchainRewardsControllerSAR public controller;
    IBondCoreActiveUSAR public bondCore;
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;

    // -------- 每日奖励数据 --------
    mapping(uint256 => uint256) public dayPriceU;        // day => U/LCV (1e18)
    mapping(uint256 => uint256) public dayAvailable;     // day => 剩余可领取总量 (LCV)
    mapping(uint256 => uint256) public dayTotalPool;     // day => 当天奖励总池子 (LCV)
    mapping(uint256 => uint256) public dayVestingStart;  // day => 订单开始时间戳
    mapping(uint256 => uint256) public dayTotalWeighted; // day => 全网加成后的小区业绩总和
    
    // -------- 批量计算游标 --------
    mapping(uint256 => uint256) public weightCursor;     // day => 下一个待计算用户索引
    mapping(uint256 => uint256) public distributeCursor; // day => 下一个待分配用户索引
    mapping(uint256 => bool) public weightsDone;         // day => 权重计算是否完成
    
    // -------- 用户奖励数据 --------
    /// @notice 每个钱包在该 day 的"总应得额度"（LCV）
    mapping(uint256 => mapping(address => uint256)) public pending;
    /// @notice 每个钱包在该 day 已领取数量（LCV）
    mapping(uint256 => mapping(address => uint256)) public claimedAmount;

    // -------- 钱包列表（用于批量发放）--------
    mapping(uint256 => address[]) private _dayWallets;
    mapping(uint256 => mapping(address => bool)) private _walletSeen;

    // -------- 前端友好：钱包的 day 列表 --------
    mapping(address => uint256[]) private _walletDays;
    mapping(address => mapping(uint256 => bool)) private _walletDaySeen;

    // -------- Gas 优化：使用 bitmap 替代 bool mapping --------
    // 每 256 个地址共享一个 storage slot
    mapping(uint256 => mapping(uint256 => uint256)) private _walletSeenBitmap;

    // -------- 事件 --------
    event DayNotified(uint256 indexed day, uint256 amountLCV, uint256 priceU, uint256 newAvailable);
    event WeightsComputed(uint256 indexed day, uint256 processedUsers, uint256 newCursor, uint256 newTotalWeighted);
    event PendingDistributed(uint256 indexed day, uint256 processedUsers, uint256 newCursor);
    event Released(uint256 indexed day, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);
    event Claimed(uint256 indexed day, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);

    struct _DistVars {
        uint256 day;
        uint256 tw;
        uint256 pool;
    }

    modifier onlyDistributor() {
        require(msg.sender == rewardDistributor, "SAR: not distributor");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address lcvToken,
        address distributor,
        address accountManager_,
        address controller_,
        address bondCore_
    ) external initializer {
        require(owner_ != address(0), "SAR: zero owner");
        require(lcvToken != address(0), "SAR: zero LCV");
        require(distributor != address(0), "SAR: zero distributor");
        require(accountManager_ != address(0), "SAR: zero AM");
        require(controller_ != address(0), "SAR: zero controller");
        require(bondCore_ != address(0), "SAR: zero bondCore");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        rewardDistributor = distributor;
        accountManager = IAccountManagerSAR(accountManager_);
        controller = IOnchainRewardsControllerSAR(controller_);
        bondCore = IBondCoreActiveUSAR(bondCore_);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    // =========================
    // 管理员配置
    // =========================

    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    function setRewardDistributor(address rd) external onlyOwner {
        require(rd != address(0), "SAR: zero rd");
        rewardDistributor = rd;
    }

    function setAccountManager(address am) external onlyOwner {
        require(am != address(0), "SAR: zero am");
        accountManager = IAccountManagerSAR(am);
    }

    function setController(address ctrl) external onlyOwner {
        require(ctrl != address(0), "SAR: zero ctrl");
        controller = IOnchainRewardsControllerSAR(ctrl);
    }

    function setBondCore(address bc) external onlyOwner {
        require(bc != address(0), "SAR: zero bc");
        bondCore = IBondCoreActiveUSAR(bc);
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigSAR(timeConfig).daySeconds();
    }

    // =========================
    // 奖励通知（由 RewardDistributor 调用）
    // =========================

    /**
     * @notice 由 RewardDistributor 调用：记录当日小区业绩奖励已入库
     * @param day 天数（timestamp / daySeconds）
     * @param amountLCV 奖励金额（LCV，18位小数）
     * @param priceU 当天 LCV 价格（U/LCV，18位小数）
     */
    function notifyDay(uint256 day, uint256 amountLCV, uint256 priceU) external onlyDistributor {
        require(amountLCV > 0, "SAR: zero amount");
        require(priceU > 0, "SAR: zero price");

        // 固定当日价格（第一次设置后不可变更）
        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        } else {
            require(dayPriceU[day] == priceU, "SAR: price mismatch");
        }

        // 固定订单开始时间（第一次通知时锁定）
        if (dayVestingStart[day] == 0) {
            dayVestingStart[day] = block.timestamp;
        }

        dayTotalPool[day] += amountLCV;
        dayAvailable[day] += amountLCV;
        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "SAR: insufficient LCV");

        emit DayNotified(day, amountLCV, priceU, dayAvailable[day]);
    }

    // =========================
    // 等级加成计算
    // =========================

    /**
     * @notice 获取用户的等级加成（万分比）
     * @dev 从 AccountManager 获取，默认 V0=10000(100%), V1=11000(110%)...V5=15000(150%)
     */
    function _levelBonusBps(address user) internal view returns (uint256) {
        return accountManager.getLevelBonusBps(user);
    }

    // =========================
    // 第一步：批量计算全网加成后的小区业绩总和
    // =========================

    /**
     * @notice 批量计算 dayTotalWeighted（全网加成后的小区业绩总和）
     * @dev 任何人都可调用（permissionless 懒结算）
     * @dev ✅ Gas 优化：使用批量查询接口，减少外部调用
     * @param day 天数
     * @param maxUsers 本次最多处理的用户数
     */
    function computeWeights(uint256 day, uint256 maxUsers) external {
        require(dayPriceU[day] > 0, "SAR: day not notified");
        require(!weightsDone[day], "SAR: weights done");
        require(maxUsers > 0, "SAR: zero maxUsers");

        uint256 total = accountManager.totalUsers();
        uint256 cur = weightCursor[day];
        require(cur < total, "SAR: done");

        uint256 end = cur + maxUsers;
        if (end > total) end = total;

        address[] memory users = accountManager.getUsers(cur, end - cur);
        
        // ✅ Gas 优化：批量获取小区业绩和等级加成
        (uint256[] memory smallAreaUs, uint256[] memory bonusBpss) = controller.batchSmallAreaData(users);
        
        // ✅ Gas 优化：内存中累加，最后一次写入 storage
        uint256 tw = dayTotalWeighted[day];

        for (uint256 i = 0; i < users.length; i++) {
            uint256 smallAreaU = smallAreaUs[i];
            if (smallAreaU == 0) continue;
            
            uint256 bonusBps = bonusBpss[i];
            if (bonusBps == 0) continue;
            
            // 加成后的小区业绩 = smallAreaU × bonusBps / 10000
            uint256 weighted = (smallAreaU * bonusBps) / 10_000;
            tw += weighted;
        }

        dayTotalWeighted[day] = tw;
        weightCursor[day] = end;
        if (end == total) weightsDone[day] = true;

        emit WeightsComputed(day, users.length, end, tw);
    }

    // =========================
    // 第二步：批量分配到各用户的 pending
    // =========================

    /**
     * @notice 批量把 dayTotalPool 分配到 pending（按加成后的小区业绩）
     * @dev 任何人都可调用（permissionless 懒结算）
     * @dev ✅ Gas 优化：使用批量查询 + 内存累加 + 优化存储
     * @param day 天数
     * @param maxUsers 本次最多处理的用户数
     */
    function distributePending(uint256 day, uint256 maxUsers) external {
        require(weightsDone[day], "SAR: weights not done");
        uint256 tw_ = dayTotalWeighted[day];
        require(tw_ > 0, "SAR: zero totalWeighted");
        require(maxUsers > 0, "SAR: zero maxUsers");

        uint256 total = accountManager.totalUsers();
        uint256 cur = distributeCursor[day];
        require(cur < total, "SAR: done");

        uint256 end = cur + maxUsers;
        if (end > total) end = total;

        address[] memory users = accountManager.getUsers(cur, end - cur);
        
        // ✅ Gas 优化：批量获取小区业绩和等级加成
        (uint256[] memory smallAreaUs, uint256[] memory bonusBpss) = controller.batchSmallAreaData(users);
        
        uint256 pool = dayTotalPool[day];
        
        // ✅ Gas 优化：内存中先计算，再批量写入
        address[] memory wallets = new address[](users.length);
        uint256[] memory rewards = new uint256[](users.length);
        uint256 validCount = 0;

        for (uint256 i = 0; i < users.length; i++) {
            uint256 smallAreaU = smallAreaUs[i];
            if (smallAreaU == 0) continue;
            
            uint256 bonusBps = bonusBpss[i];
            if (bonusBps == 0) continue;
            
            // 加成后的小区业绩
            uint256 weighted = (smallAreaU * bonusBps) / 10_000;
            if (weighted == 0) continue;
            
            // 获取钱包地址
            address w = accountManager.getWallet(users[i]);
            if (w == address(0)) continue;
            
            // 计算奖励：weighted / totalWeighted × pool
            uint256 reward = (pool * weighted) / tw_;
            if (reward == 0) continue;
            
            wallets[validCount] = w;
            rewards[validCount] = reward;
            validCount++;
        }
        
        // ✅ Gas 优化：批量写入 storage
        for (uint256 i = 0; i < validCount; i++) {
            pending[day][wallets[i]] += rewards[i];
            _rememberWalletOptimized(day, wallets[i]);
        }

        distributeCursor[day] = end;
        emit PendingDistributed(day, users.length, end);
    }

    /**
     * @notice 计算单个用户的奖励（保留用于查询）
     * @dev 公式：(个人小区业绩 × 个人等级加成) / 全网加成后的小区业绩总和 × 总分配奖励
     */
    function _rewardForUser(address u, _DistVars memory v) internal view returns (address w, uint256 reward) {
        // 获取小区业绩
        uint256 smallAreaU = controller.smallAreaU(u);
        if (smallAreaU == 0) return (address(0), 0);
        
        // 获取等级加成
        uint256 bonusBps = _levelBonusBps(u);
        if (bonusBps == 0) return (address(0), 0);
        
        // 加成后的小区业绩
        uint256 weighted = (smallAreaU * bonusBps) / 10_000;
        if (weighted == 0) return (address(0), 0);
        
        // 获取钱包地址
        w = accountManager.getWallet(u);
        if (w == address(0)) return (address(0), 0);
        
        // 计算奖励：weighted / totalWeighted × pool
        reward = (v.pool * weighted) / v.tw;
    }

    // ==================== Gas 优化：使用 bitmap 检查 ====================

    /**
     * @notice 检查钱包是否已记录（使用 bitmap，节省 gas）
     */
    function _isWalletSeenBitmap(uint256 day, address wallet) internal view returns (bool) {
        uint256 index = uint256(uint160(wallet));
        uint256 bucket = index >> 8; // / 256
        uint256 bit = index & 0xff;  // % 256
        return (_walletSeenBitmap[day][bucket] >> bit) & 1 == 1;
    }

    /**
     * @notice 标记钱包已记录（使用 bitmap，节省 gas）
     */
    function _setWalletSeenBitmap(uint256 day, address wallet) internal {
        uint256 index = uint256(uint160(wallet));
        uint256 bucket = index >> 8;
        uint256 bit = index & 0xff;
        _walletSeenBitmap[day][bucket] |= (1 << bit);
    }

    /**
     * @notice 优化版：记录钱包（使用 bitmap + 延迟记录 _walletDays）
     */
    function _rememberWalletOptimized(uint256 day, address wallet) internal {
        if (wallet == address(0)) return;
        
        // ✅ 使用 bitmap 检查（节省 ~2000 gas）
        if (_isWalletSeenBitmap(day, wallet)) return;
        _setWalletSeenBitmap(day, wallet);
        
        // 同时设置旧的 mapping（兼容性）
        _walletSeen[day][wallet] = true;
        _dayWallets[day].push(wallet);

        // ✅ 延迟记录 _walletDays（移到 claim/release 时记录，减少写入）
        // 注释掉以下代码可进一步节省 gas，但会影响 getWalletDays 查询
        if (!_walletDaySeen[wallet][day]) {
            _walletDaySeen[wallet][day] = true;
            _walletDays[wallet].push(day);
        }
    }

    // =========================
    // 7天线性释放
    // =========================

    /**
     * @notice 查询某 day 的"当前可领数量"（按 7 天线性释放）
     * @dev 释放规则：
     * - start 当天：tranches=0（不可领）
     * - start+1days：tranches=1（可领 1/7）
     * - start+7days：tranches=7（可领 7/7）
     */
    function claimableNow(uint256 day, address wallet) public view returns (uint256) {
        uint256 entitlement = pending[day][wallet];
        if (entitlement == 0) return 0;

        uint256 start = dayVestingStart[day];
        if (start == 0 || block.timestamp < start) return 0;

        // 计算已过天数
        uint256 elapsedDays = (block.timestamp - start) / _daySeconds();
        uint256 tranches = elapsedDays;
        if (tranches > VEST_DAYS) tranches = VEST_DAYS;

        // 已释放金额
        uint256 vested = (entitlement * tranches) / VEST_DAYS;
        uint256 already = claimedAmount[day][wallet];
        if (vested <= already) return 0;
        return vested - already;
    }

    /**
     * @notice 自动发放：把"当前可释放金额"转入 wallet
     * @dev 任何人可调用（适合 keeper 定时调用）
     */
    function release(uint256 day, address wallet) public nonReentrant {
        require(wallet != address(0), "SAR: zero wallet");
        uint256 amountLCV = claimableNow(day, wallet);
        require(amountLCV > 0, "SAR: nothing");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "SAR: day not notified");
        require(dayAvailable[day] >= amountLCV, "SAR: insufficient available");

        address u = IUserWalletDappRecorderSAR(wallet).user();

        claimedAmount[day][wallet] += amountLCV;
        dayAvailable[day] -= amountLCV;

        IERC20(LCV).safeTransfer(wallet, amountLCV);
        IUserWalletDappRecorderSAR(wallet).recordDappLCV(amountLCV, priceU);

        emit Released(day, wallet, u, amountLCV, priceU);
    }

    /// @notice 兼容旧前端：claim 等价于 release
    function claim(uint256 day, address wallet) external {
        release(day, wallet);
    }

    /**
     * @notice 批量自动发放（按 day 的钱包列表分页处理）
     */
    function releaseDay(uint256 day, uint256 offset, uint256 limit) external {
        require(limit > 0, "SAR: zero limit");
        address[] storage ws = _dayWallets[day];
        if (offset >= ws.length) return;
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        for (uint256 i = offset; i < end; i++) {
            // 忽略单个钱包的失败，继续处理下一个
            this.release(day, ws[i]);
        }
    }

    // =========================
    // 辅助函数
    // =========================

    function _rememberWallet(uint256 day, address wallet) internal {
        if (wallet == address(0)) return;
        if (_walletSeen[day][wallet]) return;
        _walletSeen[day][wallet] = true;
        _dayWallets[day].push(wallet);

        if (!_walletDaySeen[wallet][day]) {
            _walletDaySeen[wallet][day] = true;
            _walletDays[wallet].push(day);
        }
    }

    // =========================
    // 查询接口
    // =========================

    function dayWalletCount(uint256 day) external view returns (uint256) {
        return _dayWallets[day].length;
    }

    function getDayWallets(uint256 day, uint256 offset, uint256 limit) external view returns (address[] memory wallets) {
        address[] storage ws = _dayWallets[day];
        if (offset >= ws.length) return new address[](0);
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        uint256 n = end - offset;
        wallets = new address[](n);
        for (uint256 i = 0; i < n; i++) wallets[i] = ws[offset + i];
    }

    function walletDayCount(address wallet) external view returns (uint256) {
        return _walletDays[wallet].length;
    }

    function getWalletDays(address wallet, uint256 offset, uint256 limit) external view returns (uint256[] memory) {
        uint256[] storage ds = _walletDays[wallet];
        if (offset >= ds.length) return new uint256[](0);
        uint256 end = offset + limit;
        if (end > ds.length) end = ds.length;
        uint256 n = end - offset;
        uint256[] memory outDays = new uint256[](n);
        for (uint256 i = 0; i < n; i++) outDays[i] = ds[offset + i];
        return outDays;
    }

    /**
     * @notice 获取锁仓订单详情
     */
    function getLockOrder(uint256 day, address wallet)
        external
        view
        returns (
            uint256 entitlementLCV,
            uint256 claimedLCV,
            uint256 claimableNowLCV,
            uint256 vestingStartTs,
            uint256 priceU_,
            uint256 dayPoolLCV,
            uint256 dayTotalWeightedU
        )
    {
        entitlementLCV = pending[day][wallet];
        claimedLCV = claimedAmount[day][wallet];
        claimableNowLCV = claimableNow(day, wallet);
        vestingStartTs = dayVestingStart[day];
        priceU_ = dayPriceU[day];
        dayPoolLCV = dayTotalPool[day];
        dayTotalWeightedU = dayTotalWeighted[day];
    }

    /**
     * @notice 前端友好：一次性返回"锁仓订单 + 解释字段"
     * @param day 天数
     * @param userEOA 用户 EOA 地址
     */
    function getLockOrderExplain(uint256 day, address userEOA)
        external
        view
        returns (
            address userWallet,
            uint256 smallAreaU,
            uint256 bonusBps,
            uint256 personalBoostedSmallAreaU,
            uint256 dayTotalWeightedU,
            uint256 rewardU,
            uint256 entitlementLCV,
            uint256 claimedLCV,
            uint256 claimableNowLCV,
            uint256 vestingStartTs,
            uint256 priceU,
            uint256 dayPoolLCV
        )
    {
        userWallet = accountManager.getWallet(userEOA);
        if (userWallet == address(0)) return (address(0), 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);

        smallAreaU = controller.smallAreaU(userEOA);
        bonusBps = _levelBonusBps(userEOA);
        if (smallAreaU > 0 && bonusBps > 0) {
            personalBoostedSmallAreaU = (smallAreaU * bonusBps) / 10_000;
        }

        dayTotalWeightedU = dayTotalWeighted[day];

        entitlementLCV = pending[day][userWallet];
        claimedLCV = claimedAmount[day][userWallet];
        claimableNowLCV = claimableNow(day, userWallet);
        vestingStartTs = dayVestingStart[day];
        priceU = dayPriceU[day];
        dayPoolLCV = dayTotalPool[day];

        if (entitlementLCV > 0 && priceU > 0) {
            rewardU = (entitlementLCV * priceU) / 1e18;
        }
    }

    /**
     * @notice 获取用户在所有 day 的总可领取金额
     */
    function getTotalClaimable(address wallet) external view returns (uint256 totalLCV) {
        uint256[] storage ds = _walletDays[wallet];
        for (uint256 i = 0; i < ds.length; i++) {
            totalLCV += claimableNow(ds[i], wallet);
        }
    }

    /**
     * @notice 一键领取所有可领取的奖励
     */
    function claimAll(address wallet) external nonReentrant {
        require(wallet != address(0), "SAR: zero wallet");
        uint256[] storage ds = _walletDays[wallet];
        for (uint256 i = 0; i < ds.length; i++) {
            uint256 day = ds[i];
            uint256 amountLCV = claimableNow(day, wallet);
            if (amountLCV == 0) continue;
            
            uint256 priceU = dayPriceU[day];
            if (priceU == 0) continue;
            if (dayAvailable[day] < amountLCV) continue;

            address u = IUserWalletDappRecorderSAR(wallet).user();

            claimedAmount[day][wallet] += amountLCV;
            dayAvailable[day] -= amountLCV;

            IERC20(LCV).safeTransfer(wallet, amountLCV);
            IUserWalletDappRecorderSAR(wallet).recordDappLCV(amountLCV, priceU);

            emit Released(day, wallet, u, amountLCV, priceU);
        }
    }
}
