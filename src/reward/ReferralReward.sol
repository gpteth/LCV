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
interface IUserWalletDappRecorderRR {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

interface IAccountManagerRR {
    function getReferrer(address user) external view returns (address);
    function getWallet(address user) external view returns (address);
}

interface IOnchainRewardsControllerRR {
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayUserCount(uint256 day) external view returns (uint256);
    function getDayUsers(uint256 day, uint256 offset, uint256 limit) external view returns (address[] memory);
}

// 时间配置接口（测试网加速时间用）
interface ITimeConfigRR {
    function daySeconds() external view returns (uint256);
}

/// @notice BondCore 接口：检查用户活跃订单
interface IBondCoreActiveBondsRR {
    function getActiveBondCount(address user) external view returns (uint256);
}

/**
 * @title ReferralReward
 * @notice B2：推荐奖励模块（直推/间推），链上统计 + 批量计算 pending + 用户按天领取
 *
 * 工作方式（MVP）：
 * 1) BondCore 在 createBond/reinvest 时把 amountU 回调给 OnchainRewardsController（①C）
 * 2) RewardDistributor.finalizeDay() 把当天推荐奖励 LCV 转入本合约，并调用 notifyDay()
 * 3) owner 调用 computeDay(day, maxUsers) 批量计算 pending（按 dayActivityU 权重）
 * 4) 用户调用 claim(day, wallet) 领取（msg.sender 必须是 wallet.user()）
 */
contract ReferralReward is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;

    uint8 public constant KIND_REF_DIRECT = 2;
    uint8 public constant KIND_REF_INDIRECT = 3;

    address public LCV;
    address public rewardDistributor;
    IAccountManagerRR public accountManager;
    IOnchainRewardsControllerRR public controller;
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;
    
    /// @notice BondCore 地址（用于检查用户是否有活跃订单）
    address public bondCore;
    
    /// @notice 国库地址（用于接收无法分配的奖励）
    address public treasury;

    mapping(uint256 => uint256) public dayPriceU;    // day => U/LCV (1e18)
    mapping(uint256 => uint256) public dayAvailable; // day => 当天剩余可领取总量（直推+间推）

    mapping(uint256 => mapping(uint8 => uint256)) public kindAvailable; // day => kind => available
    mapping(uint256 => mapping(uint8 => uint256)) public kindAssigned;   // day => kind => 已分配 pending 总量
    /// @notice 某 day 的“应得总额度”（LCV），后续按 7 天线性释放
    mapping(uint256 => mapping(uint8 => mapping(address => uint256))) public pending; // day => kind => wallet => entitlement
    /// @notice 某 day 已释放/已转入钱包的数量（LCV）
    mapping(uint256 => mapping(uint8 => mapping(address => uint256))) public claimedAmount; // day => kind => wallet => claimed
    mapping(uint256 => uint256) public computeCursor; // day => next user index
    /// @notice 某 day 的“释放开始时间”（第一次 notifyDay 时锁定）；用于 7 天线性释放
    mapping(uint256 => uint256) public dayVestingStart; // day => timestamp

    /// @notice 7天线性释放
    uint256 public constant VEST_DAYS = 7;

    /// @notice 记录某 day/kind 下有哪些钱包拿到了额度（用于批量自动发放）
    mapping(uint256 => mapping(uint8 => address[])) private _dayWallets;
    mapping(uint256 => mapping(uint8 => mapping(address => bool))) private _walletSeen;

    /// @notice ✅ 前端友好：记录“某钱包在某 kind 下有哪些 day 的锁仓订单”（用于分页展示）
    mapping(uint8 => mapping(address => uint256[])) private _walletDays;
    mapping(uint8 => mapping(address => mapping(uint256 => bool))) private _walletDaySeen;

    event DayNotified(uint256 indexed day, uint256 directAmount, uint256 indirectAmount, uint256 priceU, uint256 newAvailable);
    event Computed(uint256 indexed day, uint8 indexed kind, uint256 processedUsers, uint256 newCursor);
    event Released(uint256 indexed day, uint8 indexed kind, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);

    modifier onlyDistributor() {
        require(msg.sender == rewardDistributor, "RR: not distributor");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address lcvToken, address distributor, address accountManager_, address controller_)
        external
        initializer
    {
        require(owner_ != address(0), "RR: zero owner");
        require(lcvToken != address(0), "RR: zero LCV");
        require(distributor != address(0), "RR: zero distributor");
        require(accountManager_ != address(0), "RR: zero AM");
        require(controller_ != address(0), "RR: zero controller");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        rewardDistributor = distributor;
        accountManager = IAccountManagerRR(accountManager_);
        controller = IOnchainRewardsControllerRR(controller_);
    }

    /// @notice 重新初始化（用于修复未正确初始化的代理合约）
    function reinitialize(address owner_, address lcvToken, address distributor, address accountManager_, address controller_)
        external
        reinitializer(2)
    {
        require(owner_ != address(0), "RR: zero owner");
        require(lcvToken != address(0), "RR: zero LCV");
        require(distributor != address(0), "RR: zero distributor");
        require(accountManager_ != address(0), "RR: zero AM");
        require(controller_ != address(0), "RR: zero controller");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        rewardDistributor = distributor;
        accountManager = IAccountManagerRR(accountManager_);
        controller = IOnchainRewardsControllerRR(controller_);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// @notice 设置时间配置合约（测试网加速时间用）
    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    function setRewardDistributor(address rd) external onlyOwner {
        require(rd != address(0), "RR: zero rd");
        rewardDistributor = rd;
    }

    /// @notice Admin: 设置 BondCore 地址（用于检查用户活跃订单）
    function setBondCore(address _bondCore) external onlyOwner {
        require(_bondCore != address(0), "RR: zero bondCore");
        bondCore = _bondCore;
    }

    /// @notice Admin: 设置国库地址（接收无法分配的奖励）
    function setTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "RR: zero treasury");
        treasury = _treasury;
    }

    /// @notice Admin: 设置 Controller 地址（OnchainRewardsController）
    function setController(address _controller) external onlyOwner {
        require(_controller != address(0), "RR: zero controller");
        controller = IOnchainRewardsControllerRR(_controller);
    }

    /// @notice Admin: 设置 AccountManager 地址
    function setAccountManager(address _am) external onlyOwner {
        require(_am != address(0), "RR: zero AM");
        accountManager = IAccountManagerRR(_am);
    }

    /// @notice Admin: 补录 notifyDay（用于修复数据）
    function adminNotifyDay(uint256 day, uint256 directAmount, uint256 indirectAmount, uint256 priceU) external onlyOwner {
        require(priceU > 0, "RR: zero price");
        require(directAmount > 0 || indirectAmount > 0, "RR: zero amount");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        }
        if (dayVestingStart[day] == 0) {
            dayVestingStart[day] = block.timestamp;
        }

        uint256 total = directAmount + indirectAmount;
        dayAvailable[day] += total;

        if (directAmount > 0) kindAvailable[day][KIND_REF_DIRECT] += directAmount;
        if (indirectAmount > 0) kindAvailable[day][KIND_REF_INDIRECT] += indirectAmount;
    }

    /// @notice Admin: 修正错误的 dayPriceU（用于修复历史数据）
    function adminFixDayPriceU(uint256 day, uint256 newPriceU) external onlyOwner {
        require(newPriceU > 0, "RR: zero price");
        dayPriceU[day] = newPriceU;
    }

    /// @notice Admin: 修正错误的 pending 值（用于修复历史数据）
    /// @param day 日期
    /// @param kind KIND_REF_DIRECT(2) 或 KIND_REF_INDIRECT(3)
    /// @param wallet 钱包地址
    /// @param oldAmount 原来的 pending 金额
    /// @param newAmount 修正后的 pending 金额
    function adminFixPending(uint256 day, uint8 kind, address wallet, uint256 oldAmount, uint256 newAmount) external onlyOwner {
        require(kind == KIND_REF_DIRECT || kind == KIND_REF_INDIRECT, "RR: invalid kind");
        require(pending[day][kind][wallet] == oldAmount, "RR: old amount mismatch");
        
        // 计算差额
        if (newAmount > oldAmount) {
            // 增加 pending
            uint256 diff = newAmount - oldAmount;
            pending[day][kind][wallet] = newAmount;
            kindAssigned[day][kind] += diff;
        } else if (newAmount < oldAmount) {
            // 减少 pending
            uint256 diff = oldAmount - newAmount;
            pending[day][kind][wallet] = newAmount;
            kindAssigned[day][kind] -= diff;
            // 将差额返回 kindAvailable
            kindAvailable[day][kind] += diff;
        }
        // 如果相等则不变
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigRR(timeConfig).daySeconds();
    }

    function notifyDay(uint256 day, uint256 directAmount, uint256 indirectAmount, uint256 priceU) external onlyDistributor {
        require(priceU > 0, "RR: zero price");
        require(directAmount > 0 || indirectAmount > 0, "RR: zero amount");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        } else {
            require(dayPriceU[day] == priceU, "RR: price mismatch");
        }

        // 固定该 day 的“释放开始时间”（第一次通知时锁定）
        if (dayVestingStart[day] == 0) {
            dayVestingStart[day] = block.timestamp;
        }

        uint256 total = directAmount + indirectAmount;
        dayAvailable[day] += total;

        if (directAmount > 0) kindAvailable[day][KIND_REF_DIRECT] += directAmount;
        if (indirectAmount > 0) kindAvailable[day][KIND_REF_INDIRECT] += indirectAmount;

        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "RR: insufficient LCV");

        emit DayNotified(day, directAmount, indirectAmount, priceU, dayAvailable[day]);
    }

    struct _ComputeVars {
        uint256 day;
        uint256 totalActivity;
        uint256 directPool;
        uint256 indirectPool;
    }

    /// @notice 批量计算 entitlement（按 dayActivityU 权重）
    /// @dev ✅ 允许 keeper/任何人调用推进计算；资金只会进入 UserWallet，不会被第三方拿走
    function computeDay(uint256 day, uint256 maxUsers) external {
        require(dayPriceU[day] > 0, "RR: day not notified");
        require(maxUsers > 0, "RR: zero maxUsers");

        uint256 totalActivity = controller.dayTotalActivityU(day);
        require(totalActivity > 0, "RR: no activity");
        _ComputeVars memory v = _ComputeVars({
            day: day,
            totalActivity: totalActivity,
            directPool: kindAvailable[day][KIND_REF_DIRECT],
            indirectPool: kindAvailable[day][KIND_REF_INDIRECT]
        });

        uint256 n = controller.dayUserCount(day);
        uint256 cur = computeCursor[day];
        require(cur < n, "RR: done");

        uint256 end = cur + maxUsers;
        if (end > n) end = n;

        address[] memory users = controller.getDayUsers(day, cur, end - cur);

        for (uint256 i = 0; i < users.length; i++) {
            _applyUser(users[i], v);
        }

        computeCursor[day] = end;
        emit Computed(day, KIND_REF_DIRECT, users.length, end);
        emit Computed(day, KIND_REF_INDIRECT, users.length, end);
    }

    function _applyUser(address u, _ComputeVars memory v) internal {
        uint256 au = controller.dayActivityU(v.day, u);
        if (au == 0) return;

        // 直推（kind 2）：按 directPool * au / totalActivity
        address r1 = accountManager.getReferrer(u);
        if (r1 != address(0) && v.directPool > 0) {
            uint256 reward1 = (v.directPool * au) / v.totalActivity;
            if (reward1 > 0) {
                // ✅ 检查直推人是否有活跃订单
                bool r1Active = true;
                if (bondCore != address(0)) {
                    r1Active = IBondCoreActiveBondsRR(bondCore).getActiveBondCount(r1) > 0;
                }
                
                if (r1Active) {
                    // 有活跃订单，正常分配给推荐人
                    address w1 = accountManager.getWallet(r1);
                    if (w1 != address(0)) {
                        pending[v.day][KIND_REF_DIRECT][w1] += reward1;
                        kindAssigned[v.day][KIND_REF_DIRECT] += reward1;
                        _rememberWallet(v.day, KIND_REF_DIRECT, w1);
                    }
                } else if (treasury != address(0)) {
                    // ✅ 没有活跃订单，奖励转到国库
                    pending[v.day][KIND_REF_DIRECT][treasury] += reward1;
                    kindAssigned[v.day][KIND_REF_DIRECT] += reward1;
                    _rememberWallet(v.day, KIND_REF_DIRECT, treasury);
                }
            }
        }

        // 间推（kind 3）：按 indirectPool * au / totalActivity
        address r2 = r1 == address(0) ? address(0) : accountManager.getReferrer(r1);
        if (r2 != address(0) && v.indirectPool > 0) {
            uint256 reward2 = (v.indirectPool * au) / v.totalActivity;
            if (reward2 > 0) {
                // ✅ 检查间推人是否有活跃订单
                bool r2Active = true;
                if (bondCore != address(0)) {
                    r2Active = IBondCoreActiveBondsRR(bondCore).getActiveBondCount(r2) > 0;
                }
                
                if (r2Active) {
                    // 有活跃订单，正常分配给推荐人
                    address w2 = accountManager.getWallet(r2);
                    if (w2 != address(0)) {
                        pending[v.day][KIND_REF_INDIRECT][w2] += reward2;
                        kindAssigned[v.day][KIND_REF_INDIRECT] += reward2;
                        _rememberWallet(v.day, KIND_REF_INDIRECT, w2);
                    }
                } else if (treasury != address(0)) {
                    // ✅ 没有活跃订单，奖励转到国库
                    pending[v.day][KIND_REF_INDIRECT][treasury] += reward2;
                    kindAssigned[v.day][KIND_REF_INDIRECT] += reward2;
                    _rememberWallet(v.day, KIND_REF_INDIRECT, treasury);
                }
            }
        }
    }

    /**
     * @notice 查询：当前可释放到钱包的数量（LCV）
     */
    function claimableNow(uint256 day, uint8 kind, address wallet) public view returns (uint256) {
        if (wallet == address(0)) return 0;
        if (kind != KIND_REF_DIRECT && kind != KIND_REF_INDIRECT) return 0;
        uint256 entitlement = pending[day][kind][wallet];
        if (entitlement == 0) return 0;

        uint256 start = dayVestingStart[day];
        if (start == 0 || block.timestamp < start) return 0;

        uint256 elapsedDays = (block.timestamp - start) / _daySeconds();
        uint256 tranches = elapsedDays;
        if (tranches > VEST_DAYS) tranches = VEST_DAYS;

        uint256 vested = (entitlement * tranches) / VEST_DAYS;
        uint256 already = claimedAmount[day][kind][wallet];
        if (vested <= already) return 0;
        return vested - already;
    }

    /**
     * @notice ✅ 自动发放：把“当前可释放金额”转入 wallet（任何人可调用）
     * @dev 资金始终转入 wallet，不会转给调用者；适合 keeper 定时调用实现“无需用户点击领取”
     */
    function release(uint256 day, uint8 kind, address wallet) public nonReentrant {
        require(kind == KIND_REF_DIRECT || kind == KIND_REF_INDIRECT, "RR: bad kind");
        require(wallet != address(0), "RR: zero wallet");
        uint256 amountLCV = claimableNow(day, kind, wallet);
        require(amountLCV > 0, "RR: nothing");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "RR: day not notified");
        require(dayAvailable[day] >= amountLCV, "RR: insufficient available");

        address u = IUserWalletDappRecorderRR(wallet).user();

        claimedAmount[day][kind][wallet] += amountLCV;
        dayAvailable[day] -= amountLCV;

        IERC20(LCV).safeTransfer(wallet, amountLCV);
        IUserWalletDappRecorderRR(wallet).recordDappLCV(amountLCV, priceU);

        emit Released(day, kind, wallet, u, amountLCV, priceU);
    }

    /// @notice 兼容旧前端：claim 等价于 release
    function claim(uint256 day, uint8 kind, address wallet) external {
        release(day, kind, wallet);
    }

    /// @notice ✅ 批量自动发放（按 day/kind 的钱包列表分页处理）
    function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit) external {
        require(kind == KIND_REF_DIRECT || kind == KIND_REF_INDIRECT, "RR: bad kind");
        require(limit > 0, "RR: zero limit");
        address[] storage ws = _dayWallets[day][kind];
        if (offset >= ws.length) return;
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        for (uint256 i = offset; i < end; i++) {
            // ignore failures per wallet; keep batch progress
            this.release(day, kind, ws[i]);
        }
    }

    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256) {
        return _dayWallets[day][kind].length;
    }

    function getDayWallets(uint256 day, uint8 kind, uint256 offset, uint256 limit) external view returns (address[] memory wallets) {
        address[] storage ws = _dayWallets[day][kind];
        if (offset >= ws.length) return new address[](0);
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        uint256 n = end - offset;
        wallets = new address[](n);
        for (uint256 i = 0; i < n; i++) wallets[i] = ws[offset + i];
    }

    function _rememberWallet(uint256 day, uint8 kind, address wallet) internal {
        if (_walletSeen[day][kind][wallet]) return;
        _walletSeen[day][kind][wallet] = true;
        _dayWallets[day][kind].push(wallet);

        // 同步记录 wallet 的 day 列表（给前端做“锁仓订单列表”）
        if (!_walletDaySeen[kind][wallet][day]) {
            _walletDaySeen[kind][wallet][day] = true;
            _walletDays[kind][wallet].push(day);
        }
    }

    // =========================
    // 前端：锁仓订单列表（分页）
    // =========================

    /// @notice 某钱包在某 kind 下“有多少个 day 锁仓订单”
    function walletDayCount(uint8 kind, address wallet) external view returns (uint256) {
        return _walletDays[kind][wallet].length;
    }

    /// @notice 分页读取某钱包在某 kind 下的 day 列表（用于前端渲染锁仓订单）
    function getWalletDays(uint8 kind, address wallet, uint256 offset, uint256 limit) external view returns (uint256[] memory) {
        uint256[] storage ds = _walletDays[kind][wallet];
        if (offset >= ds.length) return new uint256[](0);
        uint256 end = offset + limit;
        if (end > ds.length) end = ds.length;
        uint256 n = end - offset;
        uint256[] memory outDays = new uint256[](n);
        for (uint256 i = 0; i < n; i++) outDays[i] = ds[offset + i];
        return outDays;
    }

    /// @notice 前端读取单笔“锁仓订单”详情（day + kind + wallet）
    function getLockOrder(uint256 day, uint8 kind, address wallet)
        external
        view
        returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 claimableNowLCV, uint256 vestingStartTs, uint256 priceU_)
    {
        entitlementLCV = pending[day][kind][wallet];
        claimedLCV = claimedAmount[day][kind][wallet];
        claimableNowLCV = claimableNow(day, kind, wallet);
        vestingStartTs = dayVestingStart[day];
        priceU_ = dayPriceU[day];
    }
}


