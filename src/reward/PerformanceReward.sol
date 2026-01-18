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
interface IUserWalletDappRecorderPR {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

interface IAccountManagerPR {
    function totalUsers() external view returns (uint256);
    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory);
    function getWallet(address user) external view returns (address);
}

interface IOnchainRewardsControllerPR {
    function smallAreaU(address user) external view returns (uint256);
}

interface IBondCoreActiveU {
    function activeTotalU(address user) external view returns (uint256);
}

// 时间配置接口（测试网加速时间用）
interface ITimeConfigPR {
    function daySeconds() external view returns (uint256);
}

/**
 * @title PerformanceReward
 * @notice B2：业绩/团队奖励模块，链上统计 + 批量计算 pending + 用户按天领取
 */
contract PerformanceReward is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;

    uint8 public constant KIND_TEAM = 4;
    uint256 public constant VEST_DAYS = 7;

    address public LCV;
    address public rewardDistributor;
    IAccountManagerPR public accountManager;
    IOnchainRewardsControllerPR public controller;
    IBondCoreActiveU public bondCore;
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;

    mapping(uint256 => uint256) public dayPriceU;    // day => U/LCV (1e18)
    /// @notice 当天可领取剩余总量（随 claim 递减）
    mapping(uint256 => uint256) public dayAvailable; // day => remaining claimable total (LCV)
    /// @notice 当天奖励总池子（固定，不随 claim 变化；用于 distributePending 的分母池）
    mapping(uint256 => uint256) public dayTotalPool; // day => total pool amount (LCV)
    /// @notice 当天“订单开始时间”（第一次 notifyDay 时固定）；用于 7 天线性释放
    mapping(uint256 => uint256) public dayVestingStart; // day => timestamp
    mapping(uint256 => uint256) public dayTotalWeighted; // day => sum(weightedPerformance)
    mapping(uint256 => uint256) public weightCursor; // day => next user idx for totalWeighted
    mapping(uint256 => uint256) public distributeCursor; // day => next user idx for pending distribute
    mapping(uint256 => bool) public weightsDone;
    /// @notice 每个钱包在该 day 的“总应得额度”（LCV），由 distributePending 写入；后续按 7 天线性释放逐步可领
    mapping(uint256 => mapping(address => uint256)) public pending; // day => wallet => entitlement amount
    /// @notice 每个钱包在该 day 已领取数量（LCV）
    mapping(uint256 => mapping(address => uint256)) public claimedAmount; // day => wallet => claimed

    /// @notice 记录某 day 下有哪些钱包拿到了额度（用于批量自动发放）
    mapping(uint256 => address[]) private _dayWallets;
    mapping(uint256 => mapping(address => bool)) private _walletSeen;

    /// @notice ✅ 前端友好：记录“某钱包有哪些 day 锁仓订单”（用于分页展示）
    mapping(address => uint256[]) private _walletDays;
    mapping(address => mapping(uint256 => bool)) private _walletDaySeen;

    event DayNotified(uint256 indexed day, uint256 amountLCV, uint256 priceU, uint256 newAvailable);
    event Claimed(uint256 indexed day, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);
    event WeightsComputed(uint256 indexed day, uint256 processedUsers, uint256 newCursor, uint256 newTotalWeighted);
    event PendingDistributed(uint256 indexed day, uint256 processedUsers, uint256 newCursor);
    event Released(uint256 indexed day, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);

    struct _DistVars {
        uint256 day;
        uint256 tw;
        uint256 pool;
    }

    modifier onlyDistributor() {
        require(msg.sender == rewardDistributor, "PR: not distributor");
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
        require(owner_ != address(0), "PR: zero owner");
        require(lcvToken != address(0), "PR: zero LCV");
        require(distributor != address(0), "PR: zero distributor");
        require(accountManager_ != address(0), "PR: zero AM");
        require(controller_ != address(0), "PR: zero controller");
        require(bondCore_ != address(0), "PR: zero bondCore");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        rewardDistributor = distributor;
        accountManager = IAccountManagerPR(accountManager_);
        controller = IOnchainRewardsControllerPR(controller_);
        bondCore = IBondCoreActiveU(bondCore_);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// @notice 设置时间配置合约（测试网加速时间用）
    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    function setRewardDistributor(address rd) external onlyOwner {
        require(rd != address(0), "PR: zero rd");
        rewardDistributor = rd;
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigPR(timeConfig).daySeconds();
    }

    function notifyDay(uint256 day, uint256 amountLCV, uint256 priceU) external onlyDistributor {
        require(amountLCV > 0, "PR: zero amount");
        require(priceU > 0, "PR: zero price");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        } else {
            require(dayPriceU[day] == priceU, "PR: price mismatch");
        }

        // 固定“该 day 的奖励订单开始时间”（第一次通知时锁定）
        if (dayVestingStart[day] == 0) {
            dayVestingStart[day] = block.timestamp;
        }

        dayTotalPool[day] += amountLCV;
        dayAvailable[day] += amountLCV;
        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "PR: insufficient LCV");

        emit DayNotified(day, amountLCV, priceU, dayAvailable[day]);
    }

    /// @notice 等级加成（按文档：V0=100%，V1=110%...V5=150%）
    function _levelBonusBps(address user) internal view returns (uint256) {
        uint256 activeU = bondCore.activeTotalU(user);
        if (activeU >= 10_000e18) return 15000;
        if (activeU >= 7_000e18) return 14000;
        if (activeU >= 5_000e18) return 13000;
        if (activeU >= 3_000e18) return 12000;
        if (activeU >= 1_000e18) return 11000;
        if (activeU > 0) return 10000; // V0
        return 0;
    }

    /// @notice 第一步：批量计算 dayTotalWeighted（必须先跑完）
    /// @notice ✅ A方案：permissionless 懒结算可分批推进
    function computeWeights(uint256 day, uint256 maxUsers) external {
        require(dayPriceU[day] > 0, "PR: day not notified");
        require(!weightsDone[day], "PR: weights done");
        require(maxUsers > 0, "PR: zero maxUsers");

        uint256 total = accountManager.totalUsers();
        uint256 cur = weightCursor[day];
        require(cur < total, "PR: done");

        uint256 end = cur + maxUsers;
        if (end > total) end = total;

        address[] memory users = accountManager.getUsers(cur, end - cur);
        uint256 tw = dayTotalWeighted[day];

        for (uint256 i = 0; i < users.length; i++) {
            address u = users[i];
            // ✅ 新口径：只看“小区业绩”（total legs - max leg）
            uint256 perfU = controller.smallAreaU(u);
            if (perfU == 0) continue;
            uint256 bonusBps = _levelBonusBps(u);
            if (bonusBps == 0) continue;
            // weighted = perfU * bonus / 10000
            uint256 weighted = (perfU * bonusBps) / 10_000;
            tw += weighted;
        }

        dayTotalWeighted[day] = tw;
        weightCursor[day] = end;
        if (end == total) weightsDone[day] = true;

        emit WeightsComputed(day, users.length, end, tw);
    }

    /// @notice 第二步：批量把 dayAvailable 分配到 pending（按加权小区业绩）
    /// @notice ✅ A方案：permissionless 懒结算可分批推进
    function distributePending(uint256 day, uint256 maxUsers) external {
        require(weightsDone[day], "PR: weights not done");
        uint256 tw_ = dayTotalWeighted[day];
        require(tw_ > 0, "PR: zero totalWeighted");
        require(maxUsers > 0, "PR: zero maxUsers");

        uint256 total = accountManager.totalUsers();
        uint256 cur = distributeCursor[day];
        require(cur < total, "PR: done");

        uint256 end = cur + maxUsers;
        if (end > total) end = total;

        address[] memory users = accountManager.getUsers(cur, end - cur);
        // ✅ 注意：分配基于“当天总池子”，不应随用户逐步 claim 而变化
        _DistVars memory v = _DistVars({day: day, tw: tw_, pool: dayTotalPool[day]});

        for (uint256 i = 0; i < users.length; i++) {
            (address w, uint256 reward) = _rewardForUser(users[i], v);
            if (reward == 0) continue;
            pending[day][w] += reward;
            _rememberWallet(day, w);
        }

        distributeCursor[day] = end;
        emit PendingDistributed(day, users.length, end);
    }

    function _rewardForUser(address u, _DistVars memory v) internal view returns (address w, uint256 reward) {
        uint256 perfU = controller.smallAreaU(u);
        if (perfU == 0) return (address(0), 0);
        uint256 bonusBps = _levelBonusBps(u);
        if (bonusBps == 0) return (address(0), 0);
        uint256 weighted = (perfU * bonusBps) / 10_000;
        if (weighted == 0) return (address(0), 0);
        w = accountManager.getWallet(u);
        if (w == address(0)) return (address(0), 0);
        reward = (v.pool * weighted) / v.tw;
    }

    /// @notice 查询：某 day 的“可领数量”（按 7 天线性释放）
    function claimableNow(uint256 day, address wallet) public view returns (uint256) {
        uint256 entitlement = pending[day][wallet];
        if (entitlement == 0) return 0;

        uint256 start = dayVestingStart[day];
        if (start == 0 || block.timestamp < start) return 0;

        // 释放进度：满 24 小时解锁第 1/7；之后每过 1 天再解锁 1/7；第 7 天全部释放完
        // - start 当天：tranches=0（不可领）
        // - start+1days：tranches=1（可领 1/7）
        // - start+7days：tranches=7（可领 7/7）
        uint256 elapsedDays = (block.timestamp - start) / _daySeconds();
        uint256 tranches = elapsedDays;
        if (tranches > VEST_DAYS) tranches = VEST_DAYS;

        uint256 vested = (entitlement * tranches) / VEST_DAYS;
        uint256 already = claimedAmount[day][wallet];
        if (vested <= already) return 0;
        return vested - already;
    }

    /**
     * @notice ✅ 自动发放：把“当前可释放金额”转入 wallet（任何人可调用）
     * @dev 资金始终转入 wallet，不会转给调用者；适合 keeper 定时调用实现“无需用户点击领取”
     */
    function release(uint256 day, address wallet) public nonReentrant {
        require(wallet != address(0), "PR: zero wallet");
        uint256 amountLCV = claimableNow(day, wallet);
        require(amountLCV > 0, "PR: nothing");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "PR: day not notified");
        require(dayAvailable[day] >= amountLCV, "PR: insufficient available");

        address u = IUserWalletDappRecorderPR(wallet).user();

        claimedAmount[day][wallet] += amountLCV;
        dayAvailable[day] -= amountLCV;

        IERC20(LCV).safeTransfer(wallet, amountLCV);
        IUserWalletDappRecorderPR(wallet).recordDappLCV(amountLCV, priceU);

        emit Released(day, wallet, u, amountLCV, priceU);
    }

    /// @notice 兼容旧前端：claim 等价于 release
    function claim(uint256 day, address wallet) external {
        release(day, wallet);
    }

    /// @notice ✅ 批量自动发放（按 day 的钱包列表分页处理）
    function releaseDay(uint256 day, uint256 offset, uint256 limit) external {
        require(limit > 0, "PR: zero limit");
        address[] storage ws = _dayWallets[day];
        if (offset >= ws.length) return;
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        for (uint256 i = offset; i < end; i++) {
            // ignore failures per wallet; keep batch progress
            this.release(day, ws[i]);
        }
    }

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
    // 前端：锁仓订单列表（分页）
    // =========================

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
     * @notice ✅ 前端友好：一次性返回“锁仓订单 + 解释字段”
     * @dev 适用于 UI 里“红框 3 个值”（都按 day 维度，视为该 day 的锁仓订单解释字段）：
     * - 个人小区加成业绩：personalBoostedSmallAreaU
     * - 全网小区加成业绩：dayTotalWeightedU
     * - 小区收益（USDT 口径）：rewardU = entitlementLCV * priceU / 1e18
     *
     * 入参用 userEOA（而不是 userWallet），因为：
     * - smallAreaU / activeTotalU(用于 bonus) 都是按 userEOA 统计
     * - 本函数内部会反查 userWallet，减少前端调用次数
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
}


