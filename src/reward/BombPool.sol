// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";
import "../upgrade/ReentrancyGuardUpgradeable.sol";
// B2：严格按“爆破池图片规则”实现（见本文档注释）

/**
 * @notice UserWallet 最小接口：记录 DAPP 来源的 LCV 成本
 */
interface IUserWalletDappRecorderBP {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

interface IAccountManagerBP {
    function getWallet(address user) external view returns (address);
}

// 时间配置接口（测试网加速时间用）
interface ITimeConfigBP {
    function daySeconds() external view returns (uint256);
}

/**
 * @title BombPool
 * @notice B2：炸弹池奖励模块（严格按“爆破池图片规则”）
 *
 * 你图片中的规则（按 UTC 天）：
 * a) 每日奖池金额固定；今天下单只影响明天的奖池金额（系统的 T+1 兑付机制天然如此）。
 * b) 每日只分配当日奖池的 80%，剩余 20% 结转到下一期（80% 需换算成 100% 去拆分）。
 * c) 80% 的拆分（对“可分配 80%”进行再拆分）：
 *    - 14:00：最后入金的 10 笔（按入金 amountU 加权），分 40%（=> 折算到总池是 32%）
 *    - 18:00：最后入金的 10 笔（按入金 amountU 加权），分 40%（=> 折算到总池是 32%）
 *    - 06:00~24:00：剩余 20%（=> 折算到总池是 16%），按“每 1000U 订单触发的时间片”分配：
 *      1) 从 06:00 开始，第 1 笔 1000U 订单产生时，该用户获得 [06:00, 该订单时间] 区间的奖励
 *      2) 第 N 笔 1000U 订单产生时，该用户获得 [上一笔订单时间, 当前订单时间] 区间的奖励
 *      3) 到 24:00 结束后，将剩余（含最后区间 + rounding）全部给当天第 1 笔 1000U 订单用户
 *
 * 重要实现细节（与现有架构对齐）：
 * - RewardDistributor.finalizeDay(day) 在 T+1 把炸弹池份额转给 BombPool 并调用 notifyDay(day,...)
 * - 本合约把该份额记到 payoutDay = day + 1（即“发奖日”），从而让 14:00/18:00/06~24 的时间窗落在“发奖日”上
 */
contract BombPool is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;
    using Math for uint256;

    uint8 public constant KIND_BOMB = 5;
    uint256 public constant BPS_DENOMINATOR = 10_000;
    uint256 public constant CARRY_BPS = 2000;        // 20%
    uint256 public constant DISTRIBUTABLE_BPS = 8000; // 80%
    uint256 public constant SEG14_BPS_OF_TOTAL = 3200; // 80% * 40% = 32%
    uint256 public constant SEG18_BPS_OF_TOTAL = 3200; // 80% * 40% = 32%
    uint256 public constant SEG_MINUTE_BPS_OF_TOTAL = 1600; // 80% * 20% = 16%
    uint256 public constant MINUTE_START_OFFSET = 6 hours;
    uint256 public constant SEG14_OFFSET = 14 hours;
    uint256 public constant SEG18_OFFSET = 18 hours;
    uint256 public constant DAY_END_OFFSET = 24 hours;
    uint256 public constant MINUTE_WINDOW_SECONDS = 18 hours; // 06:00~24:00 = 18h
    // ===== ✅ 新增：前端“红框”查询用的段标识（避免魔法数字散落前端）=====
    // - SEGMENT_14: 14:00 段（统计 ts < 14:00 的所有下单）
    // - SEGMENT_18: 18:00 段（统计 ts < 18:00 的所有下单）
    // - SEGMENT_MINUTE: 分钟段（统计 [06:00,24:00) 且 amountU>=1000U 的合格单）
    uint8 public constant SEGMENT_14 = 14;
    uint8 public constant SEGMENT_18 = 18;
    uint8 public constant SEGMENT_MINUTE = 1;

    address public LCV;
    address public rewardDistributor;
    IAccountManagerBP public accountManager;
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;

    /// @notice payoutDay => U/LCV (1e18)
    mapping(uint256 => uint256) public dayPriceU;
    /// @notice payoutDay => 当天剩余可领取总量（只包含“可分配 80%”，不包含结转的 20%）
    mapping(uint256 => uint256) public dayAvailable;
    /// @notice payoutDay => 当天总池（=当日收到的 bomb + carryIn），用于拆分基数
    mapping(uint256 => uint256) public dayTotalPool;
    /// @notice payoutDay => 结转进来的 LCV（从上一期 20% 结转而来）
    mapping(uint256 => uint256) public carryInLCV;
    /// @notice 全局负债（=所有 dayAvailable + 所有 carryIn 的总和），用于 sanity check
    uint256 public totalLiabilityLCV;

    /// @notice payoutDay => wallet => 可领取总额度（LCV）
    mapping(uint256 => mapping(address => uint256)) public entitlementAmount;
    /// @notice payoutDay => wallet => 已领取数量（LCV）
    mapping(uint256 => mapping(address => uint256)) public claimedAmount;

    /// @notice payoutDay 下有哪些钱包拿到了额度（用于批量自动发放）
    mapping(uint256 => address[]) private _dayWallets;
    mapping(uint256 => mapping(address => bool)) private _walletSeen;

    /// @notice 钱包 => 有奖励的天数列表（用于前端查询）
    mapping(address => uint256[]) private _walletDays;
    mapping(address => mapping(uint256 => bool)) private _walletDaySeen;

    /// @notice 订单记录授权（由 BondCore 等系统合约调用）
    mapping(address => bool) public orderRecorders;

    struct Order {
        address wallet; // UserWallet
        uint256 amountU; // 入金金额（U, 1e18）
        uint256 ts;      // 下单时间
    }

    /// @notice ✅ 前端友好：带“奖金”的订单行（用于 14:00/18:00/下单奖池 页面展示）
    struct PrizeOrder {
        address wallet;   // UserWallet
        uint256 amountU;  // U, 1e18
        uint256 ts;       // unix seconds
        uint256 prizeLCV; // LCV, 1e18（该行对应的奖金；按“订单行”而不是按钱包聚合）
    }

    // payoutDay => last10 orders before 14:00 / 18:00
    mapping(uint256 => Order[]) private _last10Before14;
    mapping(uint256 => Order[]) private _last10Before18;
    // payoutDay => qualifying 1000U orders in [06:00,24:00)
    mapping(uint256 => Order[]) private _qualOrders;

    // ===== ✅ 新增：为了“用户不在最后10笔也能查到红框信息”，按段/按日记录用户最后一笔 =====
    // 说明：
    // - 14/18 段：因为只存 last10，所以必须额外记录“该段总单数 + 用户最后一笔序号 + 金额”
    // - 分钟段：合格单列表本来就存全量，但为了 O(1) 查询同样记录索引
    mapping(uint256 => uint256) public seg14OrderCount;   // payoutDay => ts < 14:00 的下单总数
    mapping(uint256 => uint256) public seg18OrderCount;   // payoutDay => ts < 18:00 的下单总数
    mapping(uint256 => uint256) public minuteQualOrderCount; // payoutDay => 分钟段合格单总数

    // payoutDay => wallet => lastPosPlus1（0 = 从未下过该段订单；>0 表示最后一笔在该段的 0-based index + 1）
    mapping(uint256 => mapping(address => uint256)) private _seg14LastPosPlus1;
    mapping(uint256 => mapping(address => uint256)) private _seg18LastPosPlus1;
    mapping(uint256 => mapping(address => uint256)) private _minuteLastPosPlus1;

    // payoutDay => wallet => 用户该段“最后一笔”的下单金额（U, 1e18）
    mapping(uint256 => mapping(address => uint256)) private _seg14LastAmountU;
    mapping(uint256 => mapping(address => uint256)) private _seg18LastAmountU;
    mapping(uint256 => mapping(address => uint256)) private _minuteLastAmountU;

    // ===== ✅ 新增：结算后奖金明细（按“订单行”存）=====
    mapping(uint256 => uint256[]) private _last10Before14Prize; // payoutDay => prizes aligned with _last10Before14
    mapping(uint256 => uint256[]) private _last10Before18Prize; // payoutDay => prizes aligned with _last10Before18
    mapping(uint256 => uint256[]) private _qualOrderPrize;      // payoutDay => prizes aligned with _qualOrders

    // ===== ✅ 新增：每段 winner（用于“上期中奖地址”展示）=====
    mapping(uint256 => address) public seg14WinnerWallet;
    mapping(uint256 => uint256) public seg14WinnerPrizeLCV;
    mapping(uint256 => address) public seg18WinnerWallet;
    mapping(uint256 => uint256) public seg18WinnerPrizeLCV;
    mapping(uint256 => address) public segMinuteWinnerWallet;
    mapping(uint256 => uint256) public segMinuteWinnerPrizeLCV;

    mapping(uint256 => bool) public settled14;
    mapping(uint256 => bool) public settled18;
    mapping(uint256 => bool) public settledMinute;
    mapping(uint256 => uint256) public carriedExtraToNext; // payoutDay => extra carry due to no winners (from distributable 80%)

    /// @notice ✅ 新增：24点后第一笔订单的钱包（用于领取分钟段剩余奖励）
    mapping(uint256 => address) public firstOrderAfterMidnight;

    event DayNotified(uint256 indexed payoutDay, uint256 totalAddedLCV, uint256 carryOutLCV, uint256 distributableLCV, uint256 priceU);
    event OrderRecorderSet(address indexed recorder, bool enabled);
    event OrderRecorded(uint256 indexed payoutDay, address indexed user, address indexed wallet, uint256 amountU, bool isQual1000, uint256 ts);
    event Settled14(uint256 indexed payoutDay, uint256 segmentLCV, uint256 totalWeightU, uint256 carriedToNext);
    event Settled18(uint256 indexed payoutDay, uint256 segmentLCV, uint256 totalWeightU, uint256 carriedToNext);
    event SettledMinute(uint256 indexed payoutDay, uint256 segmentLCV, uint256 qualCount, uint256 carriedToNext);
    event Released(uint256 indexed payoutDay, address indexed wallet, address user, uint256 claimedNowLCV, uint256 totalClaimedLCV, uint256 priceU);

    modifier onlyDistributor() {
        require(msg.sender == rewardDistributor, "BP: not distributor");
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
        address /*controller_*/ // 兼容旧构造参数：B2 严格版不再依赖 dayActivityU
    ) external initializer {
        require(owner_ != address(0), "BP: zero owner");
        require(lcvToken != address(0), "BP: zero LCV");
        require(distributor != address(0), "BP: zero distributor");
        require(accountManager_ != address(0), "BP: zero AM");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();
        LCV = lcvToken;
        rewardDistributor = distributor;
        accountManager = IAccountManagerBP(accountManager_);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function setOrderRecorder(address recorder, bool enabled) external onlyOwner {
        require(recorder != address(0), "BP: zero recorder");
        orderRecorders[recorder] = enabled;
        emit OrderRecorderSet(recorder, enabled);
    }

    /// @notice 设置时间配置合约（测试网加速时间用）
    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    function setRewardDistributor(address rd) external onlyOwner {
        require(rd != address(0), "BP: zero rd");
        rewardDistributor = rd;
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigBP(timeConfig).daySeconds();
    }

    /// @notice 公开的 daySeconds getter（供前端使用）
    function getDaySeconds() external view returns (uint256) {
        return _daySeconds();
    }

    /// @notice 获取当前 day
    function currentDay() external view returns (uint256) {
        return block.timestamp / _daySeconds();
    }

    /// @notice 按 daySeconds 缩放偏移量（测试网加速用）
    /// @dev 主网：offset 不变；测试网（300秒/天）：14 hours → 14/24 * 300 = 175 秒
    function _scaledOffset(uint256 offsetSeconds) internal view returns (uint256) {
        uint256 ds = _daySeconds();
        if (ds == 86400) return offsetSeconds; // 主网不缩放
        // 测试网按比例缩放：offset / 86400 * daySeconds
        return (offsetSeconds * ds) / 86400;
    }

    /**
     * @notice 由 BondCore（或其它系统入口）调用：记录一笔“下单入金”
     * @dev payoutDay = block.timestamp / 1 days
     */
    function recordOrder(address user, uint256 amountU) external {
        require(orderRecorders[msg.sender] || msg.sender == owner(), "BP: not recorder");
        require(user != address(0), "BP: zero user");
        require(amountU > 0, "BP: zero amountU");

        address wallet = accountManager.getWallet(user);
        require(wallet != address(0), "BP: no wallet");

        uint256 ds = _daySeconds();
        uint256 payoutDay = block.timestamp / ds;
        uint256 ts = block.timestamp;
        uint256 dayStart = payoutDay * ds;

        // last10 before 14:00 / 18:00
        if (ts < dayStart + _scaledOffset(SEG14_OFFSET)) {
            _pushLast10(_last10Before14[payoutDay], Order({wallet: wallet, amountU: amountU, ts: ts}));
            // ✅ 记录 14:00 段“总单数 + 用户最后一笔位置/金额”（用于红框：不在 last10 也能查）
            uint256 pos14 = seg14OrderCount[payoutDay];
            seg14OrderCount[payoutDay] = pos14 + 1;
            _seg14LastPosPlus1[payoutDay][wallet] = pos14 + 1; // index + 1
            _seg14LastAmountU[payoutDay][wallet] = amountU;
        }
        if (ts < dayStart + _scaledOffset(SEG18_OFFSET)) {
            _pushLast10(_last10Before18[payoutDay], Order({wallet: wallet, amountU: amountU, ts: ts}));
            uint256 pos18 = seg18OrderCount[payoutDay];
            seg18OrderCount[payoutDay] = pos18 + 1;
            _seg18LastPosPlus1[payoutDay][wallet] = pos18 + 1;
            _seg18LastAmountU[payoutDay][wallet] = amountU;
        }

        bool isQual1000 = false;
        if (amountU >= 1000e18 && ts >= dayStart + _scaledOffset(MINUTE_START_OFFSET) && ts < dayStart + _scaledOffset(DAY_END_OFFSET)) {
            isQual1000 = true;
            // 注意：这里记录的是"合格单"的 index（和 _qualOrders[payoutDay] 对齐）
            uint256 posM = minuteQualOrderCount[payoutDay];
            minuteQualOrderCount[payoutDay] = posM + 1;
            _minuteLastPosPlus1[payoutDay][wallet] = posM + 1;
            _minuteLastAmountU[payoutDay][wallet] = amountU;
            _qualOrders[payoutDay].push(Order({wallet: wallet, amountU: amountU, ts: ts}));
        }

        // ✅ 新增：记录"24点后第一笔订单"（用于领取前一天分钟段剩余奖励）
        // 条件：payoutDay > 0，前一天已经被通知（dayPriceU > 0），分钟段还没结算，还没记录过
        if (payoutDay > 0) {
            uint256 yesterday = payoutDay - 1;
            if (dayPriceU[yesterday] > 0 && !settledMinute[yesterday] && firstOrderAfterMidnight[yesterday] == address(0)) {
                firstOrderAfterMidnight[yesterday] = wallet;
            }
        }

        emit OrderRecorded(payoutDay, user, wallet, amountU, isQual1000, ts);
    }

    function _pushLast10(Order[] storage arr, Order memory o) internal {
        if (arr.length < 10) {
            arr.push(o);
            return;
        }
        // shift left by 1, keep last 9, append new
        for (uint256 i = 1; i < 10; i++) {
            arr[i - 1] = arr[i];
        }
        arr[9] = o;
    }

    /**
     * @notice RewardDistributor 调用：通知“某个 activityDay 的炸弹池份额已入库”
     * @dev 本合约把份额映射到 payoutDay = activityDay + 1（发奖日），从而时间窗对齐 14/18/06~24
     */
    function notifyDay(uint256 activityDay, uint256 amountLCV, uint256 priceU) external onlyDistributor {
        require(amountLCV > 0, "BP: zero amount");
        require(priceU > 0, "BP: zero price");

        uint256 payoutDay = activityDay + 1;

        if (dayPriceU[payoutDay] == 0) {
            dayPriceU[payoutDay] = priceU;
        } else {
            require(dayPriceU[payoutDay] == priceU, "BP: price mismatch");
        }

        // 合并 carryIn（来自上一期 20%）
        uint256 carryIn = carryInLCV[payoutDay];
        if (carryIn > 0) {
            carryInLCV[payoutDay] = 0;
        }
        uint256 totalAdded = amountLCV + carryIn;

        // 规则 b：当日只分配 80%，剩余 20% 结转到下一期
        uint256 carryOut = (totalAdded * CARRY_BPS) / BPS_DENOMINATOR;
        uint256 distributable = totalAdded - carryOut;

        dayTotalPool[payoutDay] += totalAdded;
        dayAvailable[payoutDay] += distributable;
        carryInLCV[payoutDay + 1] += carryOut;

        totalLiabilityLCV += totalAdded;
        require(IERC20(LCV).balanceOf(address(this)) >= totalLiabilityLCV, "BP: insufficient LCV");

        emit DayNotified(payoutDay, totalAdded, carryOut, distributable, priceU);
    }

    /// @notice 测试用：owner 可以直接调用 notifyDay（仅测试网使用）
    function testNotifyDay(uint256 activityDay, uint256 amountLCV, uint256 priceU) external onlyOwner {
        require(amountLCV > 0, "BP: zero amount");
        require(priceU > 0, "BP: zero price");

        uint256 payoutDay = activityDay + 1;

        if (dayPriceU[payoutDay] == 0) {
            dayPriceU[payoutDay] = priceU;
        }

        uint256 carryIn = carryInLCV[payoutDay];
        if (carryIn > 0) {
            carryInLCV[payoutDay] = 0;
        }
        uint256 totalAdded = amountLCV + carryIn;

        uint256 carryOut = (totalAdded * CARRY_BPS) / BPS_DENOMINATOR;
        uint256 distributable = totalAdded - carryOut;

        dayTotalPool[payoutDay] += totalAdded;
        dayAvailable[payoutDay] += distributable;
        carryInLCV[payoutDay + 1] += carryOut;

        totalLiabilityLCV += totalAdded;
        require(IERC20(LCV).balanceOf(address(this)) >= totalLiabilityLCV, "BP: insufficient LCV");

        emit DayNotified(payoutDay, totalAdded, carryOut, distributable, priceU);
    }

    function claimableNow(uint256 payoutDay, address wallet) external view returns (uint256) {
        if (wallet == address(0)) return 0;
        uint256 totalEnt = entitlementAmount[payoutDay][wallet];
        if (totalEnt == 0) return 0;
        uint256 already = claimedAmount[payoutDay][wallet];
        if (totalEnt <= already) return 0;
        uint256 remain = totalEnt - already;
        uint256 avail = dayAvailable[payoutDay];
        return remain <= avail ? remain : avail;
    }

    /// @notice ✅ A方案：permissionless 懒结算触发（到点后任何人可结算 14:00 段）
    function settleAt14(uint256 payoutDay) external {
        require(dayPriceU[payoutDay] > 0, "BP: day not notified");
        require(!settled14[payoutDay], "BP: settled14");

        uint256 dayStart = payoutDay * _daySeconds();
        require(block.timestamp >= dayStart + _scaledOffset(SEG14_OFFSET), "BP: too early 14");

        uint256 seg = (dayTotalPool[payoutDay] * SEG14_BPS_OF_TOTAL) / BPS_DENOMINATOR;
        Order[] storage arr = _last10Before14[payoutDay];
        uint256 totalWeight = 0;
        for (uint256 i = 0; i < arr.length; i++) totalWeight += arr[i].amountU;

        // reset prizes (safety: this function is only callable once per day)
        delete _last10Before14Prize[payoutDay];

        uint256 carried = 0;
        if (seg == 0 || totalWeight == 0) {
            carried = seg;
            _carryExtra(payoutDay, seg);
            seg14WinnerWallet[payoutDay] = address(0);
            seg14WinnerPrizeLCV[payoutDay] = 0;
        } else {
            uint256 assigned = 0;
            for (uint256 i = 0; i < arr.length; i++) {
                uint256 part = (seg * arr[i].amountU) / totalWeight;
                _last10Before14Prize[payoutDay].push(part);
                if (part == 0) continue;
                entitlementAmount[payoutDay][arr[i].wallet] += part;
                _rememberWallet(payoutDay, arr[i].wallet);
                assigned += part;
            }
            // rounding dust -> 给最后一笔（最接近“最后入金”）
            if (assigned < seg) {
                uint256 dust = seg - assigned;
                entitlementAmount[payoutDay][arr[arr.length - 1].wallet] += dust;
                _rememberWallet(payoutDay, arr[arr.length - 1].wallet);
                _last10Before14Prize[payoutDay][_last10Before14Prize[payoutDay].length - 1] += dust;
            }

            // winner: 最后一笔
            address w = arr[arr.length - 1].wallet;
            seg14WinnerWallet[payoutDay] = w;
            seg14WinnerPrizeLCV[payoutDay] = _last10Before14Prize[payoutDay][_last10Before14Prize[payoutDay].length - 1];
        }

        settled14[payoutDay] = true;
        emit Settled14(payoutDay, seg, totalWeight, carried);
    }

    /// @notice ✅ A方案：permissionless 懒结算触发（到点后任何人可结算 18:00 段）
    function settleAt18(uint256 payoutDay) external {
        require(dayPriceU[payoutDay] > 0, "BP: day not notified");
        require(!settled18[payoutDay], "BP: settled18");

        uint256 dayStart = payoutDay * _daySeconds();
        require(block.timestamp >= dayStart + _scaledOffset(SEG18_OFFSET), "BP: too early 18");

        uint256 seg = (dayTotalPool[payoutDay] * SEG18_BPS_OF_TOTAL) / BPS_DENOMINATOR;
        Order[] storage arr = _last10Before18[payoutDay];
        uint256 totalWeight = 0;
        for (uint256 i = 0; i < arr.length; i++) totalWeight += arr[i].amountU;

        delete _last10Before18Prize[payoutDay];

        uint256 carried = 0;
        if (seg == 0 || totalWeight == 0) {
            carried = seg;
            _carryExtra(payoutDay, seg);
            seg18WinnerWallet[payoutDay] = address(0);
            seg18WinnerPrizeLCV[payoutDay] = 0;
        } else {
            uint256 assigned = 0;
            for (uint256 i = 0; i < arr.length; i++) {
                uint256 part = (seg * arr[i].amountU) / totalWeight;
                _last10Before18Prize[payoutDay].push(part);
                if (part == 0) continue;
                entitlementAmount[payoutDay][arr[i].wallet] += part;
                _rememberWallet(payoutDay, arr[i].wallet);
                assigned += part;
            }
            if (assigned < seg) {
                uint256 dust = seg - assigned;
                entitlementAmount[payoutDay][arr[arr.length - 1].wallet] += dust;
                _rememberWallet(payoutDay, arr[arr.length - 1].wallet);
                _last10Before18Prize[payoutDay][_last10Before18Prize[payoutDay].length - 1] += dust;
            }

            // winner: 最后一笔
            address w = arr[arr.length - 1].wallet;
            seg18WinnerWallet[payoutDay] = w;
            seg18WinnerPrizeLCV[payoutDay] = _last10Before18Prize[payoutDay][_last10Before18Prize[payoutDay].length - 1];
        }

        settled18[payoutDay] = true;
        emit Settled18(payoutDay, seg, totalWeight, carried);
    }

    /// @notice ✅ A方案：permissionless 懒结算触发（到 24:00 后任何人可结算分钟段）
    function settleMinute(uint256 payoutDay) external {
        require(dayPriceU[payoutDay] > 0, "BP: day not notified");
        require(!settledMinute[payoutDay], "BP: settledMinute");

        uint256 dayStart = payoutDay * _daySeconds();
        require(block.timestamp >= dayStart + _scaledOffset(DAY_END_OFFSET), "BP: too early 24");

        uint256 seg = (dayTotalPool[payoutDay] * SEG_MINUTE_BPS_OF_TOTAL) / BPS_DENOMINATOR;
        Order[] storage q = _qualOrders[payoutDay];

        delete _qualOrderPrize[payoutDay];

        uint256 carried = 0;
        if (seg == 0 || q.length == 0) {
            carried = seg;
            _carryExtra(payoutDay, seg);
            segMinuteWinnerWallet[payoutDay] = address(0);
            segMinuteWinnerPrizeLCV[payoutDay] = 0;
        } else {
            uint256 start = dayStart + _scaledOffset(MINUTE_START_OFFSET);
            uint256 assigned = 0;
            for (uint256 i = 0; i < q.length; i++) {
                uint256 prev = i == 0 ? start : q[i - 1].ts;
                uint256 cur = q[i].ts;
                if (cur < prev) cur = prev;
                uint256 interval = cur - prev;
                if (interval == 0) {
                    _qualOrderPrize[payoutDay].push(0);
                    continue;
                }
                uint256 part = seg.mulDiv(interval, MINUTE_WINDOW_SECONDS);
                _qualOrderPrize[payoutDay].push(part);
                if (part == 0) continue;
                entitlementAmount[payoutDay][q[i].wallet] += part;
                _rememberWallet(payoutDay, q[i].wallet);
                assigned += part;
            }
            // 24:00 之后：把剩余（含最后区间 + rounding）给"24点后第一笔订单用户"
            // 如果没有24点后订单，fallback 给第一笔合格单用户
            if (assigned < seg) {
                uint256 dust = seg - assigned;
                address dustRecipient = firstOrderAfterMidnight[payoutDay];
                if (dustRecipient != address(0)) {
                    // ✅ 给24点后第一笔订单用户
                    entitlementAmount[payoutDay][dustRecipient] += dust;
                    _rememberWallet(payoutDay, dustRecipient);
                    // 更新 winner 信息
                    segMinuteWinnerWallet[payoutDay] = dustRecipient;
                    segMinuteWinnerPrizeLCV[payoutDay] = dust;
                } else {
                    // fallback: 给第一笔合格单用户
                    entitlementAmount[payoutDay][q[0].wallet] += dust;
                    _rememberWallet(payoutDay, q[0].wallet);
                    _qualOrderPrize[payoutDay][0] += dust;
                    segMinuteWinnerWallet[payoutDay] = q[0].wallet;
                    segMinuteWinnerPrizeLCV[payoutDay] = _qualOrderPrize[payoutDay][0];
                }
            } else {
                // 没有剩余：winner 设为空
                segMinuteWinnerWallet[payoutDay] = address(0);
                segMinuteWinnerPrizeLCV[payoutDay] = 0;
            }
        }

        settledMinute[payoutDay] = true;
        emit SettledMinute(payoutDay, seg, q.length, carried);
    }

    /**
     * @notice ✅ 前端统一状态：查询某一期(payoutDay)三个奖段是否已结算，并给出汇总标记
     * @dev
     * - dayNotified: 该期是否已由 RewardDistributor.notifyDay(activityDay) 入库（dayPriceU>0 视为已入库）
     * - allSettled: 仅当 14:00 / 18:00 / 24:00 三段都已结算才为 true
     */
    function getSettlementStatus(uint256 payoutDay)
        external
        view
        returns (
            bool dayNotified,
            bool isSettled14,
            bool isSettled18,
            bool isSettledMinute,
            bool allSettled
        )
    {
        dayNotified = dayPriceU[payoutDay] > 0;
        isSettled14 = settled14[payoutDay];
        isSettled18 = settled18[payoutDay];
        isSettledMinute = settledMinute[payoutDay];
        allSettled = isSettled14 && isSettled18 && isSettledMinute;
    }

    /**
     * @notice ✅ 红框一次性取数：我的“倒数下单金额/倒数排名”，即使我不在最后10笔也能拿到
     * @dev 口径说明（非常重要）：
     * - reverseRankAll：按“该段所有订单”倒数排名（最后一笔=1）。如果从未下过该段订单，则为 0。
     * - reverseRankInLast10/amountUInLast10：按“最后10笔榜单”口径（找不到则为 0/false）。
     * - segment 参数：使用本合约常量
     *   - SEGMENT_14(14) / SEGMENT_18(18) / SEGMENT_MINUTE(1)
     */
    function getUserReverseOrderInfo(uint256 payoutDay, address userEOA, uint8 segment)
        external
        view
        returns (
            address userWallet,
            bool hasOrder,
            uint256 lastAmountU,
            uint256 reverseRankAll,
            bool inLast10,
            uint256 reverseRankInLast10,
            uint256 amountUInLast10,
            uint256 totalOrdersInSegment
        )
    {
        userWallet = accountManager.getWallet(userEOA);
        if (userWallet == address(0)) {
            // 未注册 / 无钱包：全部返回默认 0/false
            return (address(0), false, 0, 0, false, 0, 0, 0);
        }

        if (segment == SEGMENT_14) {
            totalOrdersInSegment = seg14OrderCount[payoutDay];
            uint256 posPlus1 = _seg14LastPosPlus1[payoutDay][userWallet];
            if (posPlus1 > 0) {
                hasOrder = true;
                lastAmountU = _seg14LastAmountU[payoutDay][userWallet];
                uint256 idx = posPlus1 - 1; // 0-based
                // 倒数排名：最后一笔=1
                reverseRankAll = totalOrdersInSegment - idx;
            }

            // last10 口径：数组最多 10，扫描成本很低
            Order[] storage arr = _last10Before14[payoutDay];
            for (uint256 k = arr.length; k > 0; k--) {
                uint256 i = k - 1;
                if (arr[i].wallet == userWallet) {
                    inLast10 = true;
                    reverseRankInLast10 = arr.length - i;
                    amountUInLast10 = arr[i].amountU;
                    break;
                }
            }
            return (userWallet, hasOrder, lastAmountU, reverseRankAll, inLast10, reverseRankInLast10, amountUInLast10, totalOrdersInSegment);
        }

        if (segment == SEGMENT_18) {
            totalOrdersInSegment = seg18OrderCount[payoutDay];
            uint256 posPlus1 = _seg18LastPosPlus1[payoutDay][userWallet];
            if (posPlus1 > 0) {
                hasOrder = true;
                lastAmountU = _seg18LastAmountU[payoutDay][userWallet];
                uint256 idx = posPlus1 - 1;
                reverseRankAll = totalOrdersInSegment - idx;
            }

            Order[] storage arr = _last10Before18[payoutDay];
            for (uint256 k = arr.length; k > 0; k--) {
                uint256 i = k - 1;
                if (arr[i].wallet == userWallet) {
                    inLast10 = true;
                    reverseRankInLast10 = arr.length - i;
                    amountUInLast10 = arr[i].amountU;
                    break;
                }
            }
            return (userWallet, hasOrder, lastAmountU, reverseRankAll, inLast10, reverseRankInLast10, amountUInLast10, totalOrdersInSegment);
        }

        if (segment == SEGMENT_MINUTE) {
            totalOrdersInSegment = minuteQualOrderCount[payoutDay];
            uint256 posPlus1 = _minuteLastPosPlus1[payoutDay][userWallet];
            if (posPlus1 > 0) {
                hasOrder = true;
                lastAmountU = _minuteLastAmountU[payoutDay][userWallet];
                uint256 idx = posPlus1 - 1;
                reverseRankAll = totalOrdersInSegment - idx;
            }

            // 分钟段 last10：从 _qualOrders 末尾数 10 个
            Order[] storage q = _qualOrders[payoutDay];
            uint256 len = q.length;
            if (len > 0) {
                uint256 start = len > 10 ? (len - 10) : 0;
                uint256 n = len - start; // last10 实际长度
                for (uint256 k = n; k > 0; k--) {
                    uint256 i = start + (k - 1);
                    if (q[i].wallet == userWallet) {
                        inLast10 = true;
                        // 在 last10 里的倒数排名：最后一条=1
                        reverseRankInLast10 = (start + n) - i;
                        amountUInLast10 = q[i].amountU;
                        break;
                    }
                }
            }
            return (userWallet, hasOrder, lastAmountU, reverseRankAll, inLast10, reverseRankInLast10, amountUInLast10, totalOrdersInSegment);
        }

        // segment 非法：全部返回默认
        return (userWallet, false, 0, 0, false, 0, 0, 0);
    }

    /**
     * @notice ✅ 查询用户在某个 payoutDay 某个 segment 的奖金（即使不在 last10 榜单里也能查）
     * @dev
     * - 如果用户在 last10 榜单里：从 _last10Before14Prize / _last10Before18Prize 数组里找
     * - 如果用户不在 last10 榜单里：需要遍历全量订单数组计算（分钟段）或返回 0（14/18 段只存 last10）
     * - 注意：14/18 段只存 last10 的奖金，如果用户不在 last10，返回 0（因为历史数据已丢失）
     */
    function getUserSegmentPrize(uint256 payoutDay, address userEOA, uint8 segment)
        external
        view
        returns (uint256 prizeLCV)
    {
        address userWallet = accountManager.getWallet(userEOA);
        if (userWallet == address(0)) return 0;

        if (segment == SEGMENT_14) {
            // 14:00 段：只存 last10 的奖金，如果用户不在 last10，返回 0
            Order[] storage arr = _last10Before14[payoutDay];
            uint256[] storage prizes = _last10Before14Prize[payoutDay];
            for (uint256 i = 0; i < arr.length; i++) {
                if (arr[i].wallet == userWallet) {
                    return i < prizes.length ? prizes[i] : 0;
                }
            }
            return 0;
        }

        if (segment == SEGMENT_18) {
            // 18:00 段：只存 last10 的奖金，如果用户不在 last10，返回 0
            Order[] storage arr = _last10Before18[payoutDay];
            uint256[] storage prizes = _last10Before18Prize[payoutDay];
            for (uint256 i = 0; i < arr.length; i++) {
                if (arr[i].wallet == userWallet) {
                    return i < prizes.length ? prizes[i] : 0;
                }
            }
            return 0;
        }

        if (segment == SEGMENT_MINUTE) {
            // 分钟段：存全量订单的奖金，可以遍历查找
            Order[] storage q = _qualOrders[payoutDay];
            uint256[] storage prizes = _qualOrderPrize[payoutDay];
            for (uint256 i = 0; i < q.length; i++) {
                if (q[i].wallet == userWallet) {
                    return i < prizes.length ? prizes[i] : 0;
                }
            }
            return 0;
        }

        return 0;
    }

    function _carryExtra(uint256 payoutDay, uint256 amount) internal {
        if (amount == 0) return;
        // 从“当天可分配 80%”里挪走，结转到下一期（作为额外结转）
        require(dayAvailable[payoutDay] >= amount, "BP: insufficient available");
        dayAvailable[payoutDay] -= amount;
        carryInLCV[payoutDay + 1] += amount;
        carriedExtraToNext[payoutDay] += amount;
    }

    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10Before14(uint256 payoutDay) external view returns (Order[] memory out) {
        Order[] storage arr = _last10Before14[payoutDay];
        uint256 n = arr.length;
        out = new Order[](n);
        for (uint256 i = 0; i < n; i++) {
            out[i] = arr[n - 1 - i]; // 倒序
        }
    }

    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10Before18(uint256 payoutDay) external view returns (Order[] memory out) {
        Order[] storage arr = _last10Before18[payoutDay];
        uint256 n = arr.length;
        out = new Order[](n);
        for (uint256 i = 0; i < n; i++) {
            out[i] = arr[n - 1 - i]; // 倒序
        }
    }

    function getQualOrders(uint256 payoutDay) external view returns (Order[] memory) {
        return _qualOrders[payoutDay];
    }

    // ===== ✅ 新增：前端页面（仅最后10笔 + 奖金）=====
    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10Before14WithPrize(uint256 payoutDay) external view returns (PrizeOrder[] memory out) {
        Order[] storage arr = _last10Before14[payoutDay];
        uint256[] storage prizes = _last10Before14Prize[payoutDay];
        uint256 n = arr.length;
        out = new PrizeOrder[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 origIdx = n - 1 - i; // 倒序索引
            uint256 p = origIdx < prizes.length ? prizes[origIdx] : 0;
            out[i] = PrizeOrder({wallet: arr[origIdx].wallet, amountU: arr[origIdx].amountU, ts: arr[origIdx].ts, prizeLCV: p});
        }
    }

    function getSeg14Winner(uint256 payoutDay) external view returns (address wallet, uint256 prizeLCV) {
        wallet = seg14WinnerWallet[payoutDay];
        prizeLCV = seg14WinnerPrizeLCV[payoutDay];
    }

    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10Before18WithPrize(uint256 payoutDay) external view returns (PrizeOrder[] memory out) {
        Order[] storage arr = _last10Before18[payoutDay];
        uint256[] storage prizes = _last10Before18Prize[payoutDay];
        uint256 n = arr.length;
        out = new PrizeOrder[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 origIdx = n - 1 - i; // 倒序索引
            uint256 p = origIdx < prizes.length ? prizes[origIdx] : 0;
            out[i] = PrizeOrder({wallet: arr[origIdx].wallet, amountU: arr[origIdx].amountU, ts: arr[origIdx].ts, prizeLCV: p});
        }
    }

    function getSeg18Winner(uint256 payoutDay) external view returns (address wallet, uint256 prizeLCV) {
        wallet = seg18WinnerWallet[payoutDay];
        prizeLCV = seg18WinnerPrizeLCV[payoutDay];
    }

    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10QualOrders(uint256 payoutDay) external view returns (Order[] memory out) {
        Order[] storage q = _qualOrders[payoutDay];
        uint256 len = q.length;
        if (len == 0) return new Order[](0);
        uint256 start = len > 10 ? (len - 10) : 0;
        uint256 n = len - start;
        out = new Order[](n);
        for (uint256 i = 0; i < n; i++) {
            out[i] = q[len - 1 - i]; // 倒序：从最新的开始
        }
    }

    /// @notice ✅ 修复：返回倒序（最新的排第1）
    function getLast10QualOrdersWithPrize(uint256 payoutDay) external view returns (PrizeOrder[] memory out) {
        Order[] storage q = _qualOrders[payoutDay];
        uint256[] storage prizes = _qualOrderPrize[payoutDay];
        uint256 len = q.length;
        if (len == 0) return new PrizeOrder[](0);
        uint256 start = len > 10 ? (len - 10) : 0;
        uint256 n = len - start;
        out = new PrizeOrder[](n);
        for (uint256 i = 0; i < n; i++) {
            uint256 origIdx = len - 1 - i; // 倒序索引
            uint256 p = origIdx < prizes.length ? prizes[origIdx] : 0;
            out[i] = PrizeOrder({wallet: q[origIdx].wallet, amountU: q[origIdx].amountU, ts: q[origIdx].ts, prizeLCV: p});
        }
    }

    function getSegMinuteWinner(uint256 payoutDay) external view returns (address wallet, uint256 prizeLCV) {
        wallet = segMinuteWinnerWallet[payoutDay];
        prizeLCV = segMinuteWinnerPrizeLCV[payoutDay];
    }

    /// @notice ✅ 自动发放：把当前可领金额转入 wallet（任何人可调用）
    function release(uint256 payoutDay, address wallet) public nonReentrant {
        require(wallet != address(0), "BP: zero wallet");

        uint256 priceU = dayPriceU[payoutDay];
        require(priceU > 0, "BP: day not notified");

        address u = IUserWalletDappRecorderBP(wallet).user();

        uint256 totalEnt = entitlementAmount[payoutDay][wallet];
        require(totalEnt > 0, "BP: no entitlement");

        uint256 already = claimedAmount[payoutDay][wallet];
        require(totalEnt > already, "BP: nothing");
        uint256 toClaim = totalEnt - already;

        uint256 avail = dayAvailable[payoutDay];
        require(avail >= toClaim, "BP: insufficient available");
        claimedAmount[payoutDay][wallet] = totalEnt;
        dayAvailable[payoutDay] = avail - toClaim;
        totalLiabilityLCV -= toClaim;

        IERC20(LCV).safeTransfer(wallet, toClaim);
        IUserWalletDappRecorderBP(wallet).recordDappLCV(toClaim, priceU);

        emit Released(payoutDay, wallet, u, toClaim, totalEnt, priceU);
    }

    /// @notice 兼容旧前端：claim 等价于 release
    function claim(uint256 payoutDay, address wallet) external {
        release(payoutDay, wallet);
    }

    /// @notice ✅ 批量自动发放（按 payoutDay 的钱包列表分页处理）
    function releaseDay(uint256 payoutDay, uint256 offset, uint256 limit) external {
        require(limit > 0, "BP: zero limit");
        address[] storage ws = _dayWallets[payoutDay];
        if (offset >= ws.length) return;
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        for (uint256 i = offset; i < end; i++) {
            this.release(payoutDay, ws[i]);
        }
    }

    function dayWalletCount(uint256 payoutDay) external view returns (uint256) {
        return _dayWallets[payoutDay].length;
    }

    function getDayWallets(uint256 payoutDay, uint256 offset, uint256 limit) external view returns (address[] memory wallets) {
        address[] storage ws = _dayWallets[payoutDay];
        if (offset >= ws.length) return new address[](0);
        uint256 end = offset + limit;
        if (end > ws.length) end = ws.length;
        uint256 n = end - offset;
        wallets = new address[](n);
        for (uint256 i = 0; i < n; i++) wallets[i] = ws[offset + i];
    }

    function _rememberWallet(uint256 payoutDay, address wallet) internal {
        if (_walletSeen[payoutDay][wallet]) return;
        _walletSeen[payoutDay][wallet] = true;
        _dayWallets[payoutDay].push(wallet);
        // 同时记录到 _walletDays（用于前端按钱包查询）
        if (!_walletDaySeen[wallet][payoutDay]) {
            _walletDaySeen[wallet][payoutDay] = true;
            _walletDays[wallet].push(payoutDay);
        }
    }

    // ========== 前端友好查询接口 ==========

    /// @notice 某钱包有多少天有奖励
    function walletDayCount(address wallet) external view returns (uint256) {
        return _walletDays[wallet].length;
    }

    /// @notice 分页获取某钱包有奖励的天数列表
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

    /// @notice 获取某天某钱包的奖励详情
    function getLockOrder(uint256 payoutDay, address wallet) external view returns (
        uint256 entitlementLCV,
        uint256 claimedLCV,
        uint256 priceU
    ) {
        entitlementLCV = entitlementAmount[payoutDay][wallet];
        claimedLCV = claimedAmount[payoutDay][wallet];
        priceU = dayPriceU[payoutDay];
    }

    /// @notice ✅ 优化：一次性获取钱包的所有爆破池奖励汇总（减少 RPC 调用）
    /// @param wallet 用户钱包地址
    /// @return totalEntitlement 总权益（LCV）
    /// @return totalClaimed 已领取（LCV）
    /// @return totalClaimable 可领取（LCV）
    /// @return dayCount 有奖励的天数
    function getWalletRewardSummary(address wallet) external view returns (
        uint256 totalEntitlement,
        uint256 totalClaimed,
        uint256 totalClaimable,
        uint256 dayCount
    ) {
        uint256[] storage ds = _walletDays[wallet];
        dayCount = ds.length;
        
        for (uint256 i = 0; i < dayCount; i++) {
            uint256 day = ds[i];
            uint256 ent = entitlementAmount[day][wallet];
            uint256 cl = claimedAmount[day][wallet];
            totalEntitlement += ent;
            totalClaimed += cl;
        }
        totalClaimable = totalEntitlement > totalClaimed ? totalEntitlement - totalClaimed : 0;
    }

    /// @notice ✅ 优化：批量获取钱包所有天的奖励详情（一次 RPC 调用）
    /// @param wallet 用户钱包地址
    /// @return payoutDays 有奖励的天数数组
    /// @return entitlements 每天的权益（LCV）
    /// @return claimeds 每天已领取（LCV）
    /// @return claimables 每天可领取（LCV）
    /// @return priceUs 每天的价格（U）
    function getWalletRewardDetails(address wallet) external view returns (
        uint256[] memory payoutDays,
        uint256[] memory entitlements,
        uint256[] memory claimeds,
        uint256[] memory claimables,
        uint256[] memory priceUs
    ) {
        uint256[] storage ds = _walletDays[wallet];
        uint256 n = ds.length;
        
        payoutDays = new uint256[](n);
        entitlements = new uint256[](n);
        claimeds = new uint256[](n);
        claimables = new uint256[](n);
        priceUs = new uint256[](n);
        
        for (uint256 i = 0; i < n; i++) {
            uint256 day = ds[i];
            uint256 ent = entitlementAmount[day][wallet];
            uint256 cl = claimedAmount[day][wallet];
            
            payoutDays[i] = day;
            entitlements[i] = ent;
            claimeds[i] = cl;
            claimables[i] = ent > cl ? ent - cl : 0;
            priceUs[i] = dayPriceU[day];
        }
    }

    /// @notice 迁移历史数据到 _walletDays（仅 owner 调用一次）
    function migrateWalletDays(uint256 payoutDay, address[] calldata wallets) external onlyOwner {
        for (uint256 i = 0; i < wallets.length; i++) {
            address wallet = wallets[i];
            if (entitlementAmount[payoutDay][wallet] > 0) {
                if (!_walletDaySeen[wallet][payoutDay]) {
                    _walletDaySeen[wallet][payoutDay] = true;
                    _walletDays[wallet].push(payoutDay);
                }
            }
        }
    }
}


