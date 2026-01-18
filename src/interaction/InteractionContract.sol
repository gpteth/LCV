// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";

// 为了便于测试与后续升级，这里使用"最小 oracle 接口"，而不是强绑定某个实现合约。
interface IOracle {
    function getLCVPriceUSDT() external view returns (uint256);
    function getEPHAmountForU(uint256 amountU) external view returns (uint256);
}

// 时间配置接口（测试网加速时间用）
interface ITimeConfigIC {
    function daySeconds() external view returns (uint256);
}

// ----------------------------
// 最小 view 接口（避免循环 import）
// ----------------------------
interface IUserWalletView {
    function getDappAvgCostU() external view returns (uint256);
}

interface ILCVTokenView {
    function pair() external view returns (address);
    function bigNodeTaxReceiver() external view returns (address);
    function smallNodeTaxReceiver() external view returns (address);
    function nodeManager() external view returns (address);
    function BURN_ADDRESS() external view returns (address);
}

/// @notice Pancake v2 pair（最小接口：用于读取储备并 swap）
interface IPancakeV2PairLike {
    function token0() external view returns (address);
    function token1() external view returns (address);
    function getReserves() external view returns (uint112 reserve0, uint112 reserve1, uint32 blockTimestampLast);
    function swap(uint256 amount0Out, uint256 amount1Out, address to, bytes calldata data) external;
}

/// @notice LP 管理器（兜底用：撤LP取LCV补发）
interface ILiquidityManagerLike {
    function withdrawLCVForRewards(uint256 amountNeeded) external returns (uint256 lcvProvided, uint256 ephToTreasury);
}

/// @notice 奖励分发器（最小接口）
interface IRewardDistributorLike {
    function notifyDailyRewards(uint256 day, uint256 amountLCV, uint256 priceU) external;
}

// ========= A方案：permissionless 懒结算（T+1 触发） =========
interface IRewardDistributorAuto {
    function finalizeDay(uint256 day) external;
    function referralReward() external view returns (address);
    function performanceReward() external view returns (address);
    function nodeReward() external view returns (address);
    function bombPool() external view returns (address);
}

interface IReferralRewardAuto {
    function computeDay(uint256 day, uint256 maxUsers) external;
    function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256);
}

interface IPerformanceRewardAuto {
    function computeWeights(uint256 day, uint256 maxUsers) external;
    function distributePending(uint256 day, uint256 maxUsers) external;
    function releaseDay(uint256 day, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 day) external view returns (uint256);
}

interface INodeRewardAuto {
    function computeDay(uint256 day, uint256 maxHolders) external;
    function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 day, uint8 kind) external view returns (uint256);
}

interface IBombPoolAuto {
    function settleAt14(uint256 payoutDay) external;
    function settleAt18(uint256 payoutDay) external;
    function settleMinute(uint256 payoutDay) external;
    function releaseDay(uint256 payoutDay, uint256 offset, uint256 limit) external;
    function dayWalletCount(uint256 payoutDay) external view returns (uint256);
}

/**
 * @title InteractionContract
 * @notice Milestone 2（最小版）：用于“代理卖出”以严格满足扣税顺序
 *
 * 关键点（按你最新确认）：
 * - 先扣卖滑点/卖税 3%（大1.5%+小1.5%，不再包含 20% 黑洞销毁），并且“先其他来源、不够再扣 DAPP 来源”（这里通过参数 otherUsed/dappUsed 体现）
 * - 再对扣完 3% 后的净额（97%）计算盈利税 25%（盈利税分配：4%大节点/6%小节点/10%交互合约/5%黑洞）
 * - 最后把剩余 LCV 转给 pair（swap 逻辑后续再接 Router）
 *
 * 注意：本合约默认会被 LCVToken 设置为 taxExempt（部署 LCVToken 时把 interactionContract 传进来）。
 * 因此本合约对 pair 的 transfer 不会触发 LCVToken 的自动扣税，我们在这里“手动扣税”。
 */
contract InteractionContract is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;

    uint256 public constant PROFIT_TAX_RATE = 25; // 25%
    uint256 public constant BPS_DENOMINATOR = 10_000;

    // ========= 基础配置 =========
    address public EPH;
    address public LCV;
    IOracle public oracle;

    address public treasury;
    address public rewardReceiver;
    address public liquidityManager;

    /// @notice 入金/复投 EPH 分账比例（bps）：默认 90% 留在交互合约（兑付池），10% 打到国库
    /// @dev 这对应你在 lca-requirements + 图片里确认的规则；owner 可调整
    uint256 public bondPoolBps;
    uint256 public bondTreasuryBps;

    /// @notice 控价阈值（bps）：默认 500 = 5%
    uint256 public priceImpactBps;

    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;

    /// @notice day => 当天全网复投的 U（1e18）
    mapping(uint256 => uint256) public dailyReinvestU;

    /// @notice day => 是否已兑付
    mapping(uint256 => bool) public redeemed;

    mapping(address => bool) public authorizedRecorders;

    /// @notice 方案B：奖励模块“记账调用者”白名单（允许它们调用 UserWallet.recordDappLCV）
    mapping(address => bool) public rewardRecorders;

    /// @notice ✅ UserWallet“用户自助授权”白名单：允许被用户授权为 wallet operator 的系统合约
    /// @dev 典型：BondCore（用于 useInternal=true 时扣 internalInterestU）
    mapping(address => bool) public walletOperators;

    /// @notice BondCore 地址（Step2：债券兑付由 InteractionContract 出 EPH）
    address public bondCore;

    struct SellVars {
        address pair;
        address bigNodeTarget;
        address smallNodeTarget;
        address nodeManager;
        uint256 bigTax;
        uint256 smallTax;
        uint256 baseTax;
        uint256 netAfterBase;
        uint256 otherNet;
        uint256 dappNet;
        uint256 profitTaxTotal;
        uint256 profitToBig;
        uint256 profitToSmall;
        uint256 profitToInteraction;
        uint256 profitToBurn;
        uint256 sentToPair;
    }

    event SellExecuted(
        address indexed wallet,
        address indexed user,
        uint256 sellAmount,
        uint256 baseTax,
        uint256 profitTax,
        uint256 sentToPair
    );

    event TreasurySet(address indexed treasury);
    event RewardReceiverSet(address indexed receiver);
    event LiquidityManagerSet(address indexed manager);
    event OracleSet(address indexed oracle);
    event PriceImpactBpsSet(uint256 bps);
    event BondSplitBpsSet(uint256 poolBps, uint256 treasuryBps);
    event RecorderAuthorized(address indexed recorder, bool enabled);
    event RewardRecorderSet(address indexed recorder, bool enabled);
    event WalletOperatorSet(address indexed operator, bool enabled);
    event BondCoreSet(address indexed oldAddr, address indexed newAddr);
    event TimeConfigSet(address indexed timeConfig);
    event DailyReinvestURecorded(uint256 indexed day, uint256 amountU, uint256 newTotalU);
    event DailyRedemptionExecuted(
        uint256 indexed day,
        uint256 amountU,
        uint256 ephNeeded,
        uint256 ephSpent,
        uint256 ephToTreasury,
        uint256 requiredLCV,
        uint256 lcvBought,
        uint256 lcvFromReserveOrLP
    );

    // ===== A方案：懒结算配置（owner 可调；任何人可触发）=====
    uint256 public autoRRMaxUsers = 20;
    uint256 public autoPRMaxUsers = 20;
    uint256 public autoNRMaxHolders = 20;
    uint256 public autoReleaseLimit = 50;
    uint256 public autoBackDays = 7;

    // release offsets（用于多次触发分页推进，避免每次 offset=0 重扫）
    mapping(uint256 => mapping(uint8 => uint256)) public rrReleaseOffset; // day => kind(2/3) => offset
    mapping(uint256 => uint256) public prReleaseOffset;                   // day => offset
    mapping(uint256 => mapping(uint8 => uint256)) public nrReleaseOffset; // day => kind(0/1) => offset
    mapping(uint256 => uint256) public bpReleaseOffset;                   // payoutDay => offset

    event AutoRun(uint256 indexed day, uint256 maxOps);
    event AutoConfigSet(uint256 rrMaxUsers, uint256 prMaxUsers, uint256 nrMaxHolders, uint256 releaseLimit, uint256 backDays);

    function setAutoConfig(uint256 rrMaxUsers, uint256 prMaxUsers, uint256 nrMaxHolders, uint256 releaseLimit, uint256 backDays)
        external
        onlyOwner
    {
        require(rrMaxUsers > 0 && prMaxUsers > 0 && nrMaxHolders > 0, "IC: bad max");
        require(releaseLimit > 0, "IC: bad releaseLimit");
        require(backDays > 0 && backDays <= 30, "IC: bad backDays");
        autoRRMaxUsers = rrMaxUsers;
        autoPRMaxUsers = prMaxUsers;
        autoNRMaxHolders = nrMaxHolders;
        autoReleaseLimit = releaseLimit;
        autoBackDays = backDays;
        emit AutoConfigSet(rrMaxUsers, prMaxUsers, nrMaxHolders, releaseLimit, backDays);
    }

    /// @notice ✅ A方案：默认跑最近 autoBackDays 天的懒结算（permissionless）
    /// @dev 优化：处理最近多天，避免因某几天无操作导致奖励计算被漏掉
    function autoRun(uint256 maxOps) external {
        uint256 dayNow = currentDay();
        if (dayNow == 0) return;
        
        // 计算需要处理的天数范围
        uint256 back = autoBackDays;
        if (back == 0) back = 1;
        uint256 startDay = dayNow > back ? (dayNow - back) : 0;
        
        // 从最旧的天开始处理，确保按顺序计算
        uint256 opsLeft = maxOps;
        for (uint256 d = startDay; d < dayNow && opsLeft > 0; d++) {
            // 每天分配一定的 ops
            uint256 opsForDay = opsLeft > 20 ? 20 : opsLeft;
            _autoRunForDayInternal(d, opsForDay);
            opsLeft -= opsForDay;
        }
    }
    
    /// @notice ✅ 处理单天的懒结算（不触发事件，内部使用）
    function _autoRunForDayInternal(uint256 day, uint256 maxOps) internal {
        if (maxOps == 0) return;
        if (block.timestamp < (day + 1) * _daySeconds()) return; // T+1 之前无意义

        uint256 opsLeft = maxOps;

        // Step 1: triggerDailyRedemption(day)
        if (opsLeft > 0) {
            opsLeft--;
            this.triggerDailyRedemption(day);
        }

        address rdAddr = rewardReceiver;
        if (rdAddr.code.length == 0) return;

        // Step 2: finalizeDay(day)
        if (opsLeft > 0) {
            opsLeft--;
            IRewardDistributorAuto(rdAddr).finalizeDay(day);
        }

        // discover module addresses from RD
        address rr = IRewardDistributorAuto(rdAddr).referralReward();
        address pr = IRewardDistributorAuto(rdAddr).performanceReward();
        address nr = IRewardDistributorAuto(rdAddr).nodeReward();

        // Step 3: compute RR
        if (rr != address(0) && opsLeft > 0) {
            opsLeft--;
            IReferralRewardAuto(rr).computeDay(day, autoRRMaxUsers);
        }

        // Step 4: compute PR weights + distribute
        if (pr != address(0) && opsLeft > 0) {
            opsLeft--;
            IPerformanceRewardAuto(pr).computeWeights(day, autoPRMaxUsers);
        }
        if (pr != address(0) && opsLeft > 0) {
            opsLeft--;
            IPerformanceRewardAuto(pr).distributePending(day, autoPRMaxUsers);
        }

        // Step 5: compute NR
        if (nr != address(0) && opsLeft > 0) {
            opsLeft--;
            INodeRewardAuto(nr).computeDay(day, autoNRMaxHolders);
        }

        // Step 6: release（释放奖励到钱包）
        if (rr != address(0) && opsLeft > 0) { opsLeft--; _releaseRR(rr, day, 2); }
        if (rr != address(0) && opsLeft > 0) { opsLeft--; _releaseRR(rr, day, 3); }
        if (pr != address(0) && opsLeft > 0) { opsLeft--; _releasePR(pr, day); }
        if (nr != address(0) && opsLeft > 0) { opsLeft--; _releaseNR(nr, day, 0); }
        if (nr != address(0) && opsLeft > 0) { opsLeft--; _releaseNR(nr, day, 1); }
    }

    /// @notice ✅ A方案：指定 day 的懒结算（permissionless）
    /// @dev 建议 day=dayNow-1（T+1）；若太早/当天无复投/未配置好，会在内部被 try/catch 忽略。
    /// @dev 优化：只处理当天的 release，不再循环处理历史天数，避免 gas 耗尽
    function autoRunForDay(uint256 day, uint256 maxOps) public {
        emit AutoRun(day, maxOps);
        if (maxOps == 0) return;
        if (block.timestamp < (day + 1) * _daySeconds()) return; // T+1 之前无意义

        uint256 opsLeft = maxOps;

        // Step 1: triggerDailyRedemption(day)（permissionless）
        if (opsLeft > 0) {
            opsLeft--;
            this.triggerDailyRedemption(day);
        }

        address rdAddr = rewardReceiver;
        if (rdAddr.code.length == 0) return;

        // Step 2: finalizeDay(day)（permissionless after upgrade）
        if (opsLeft > 0) {
            opsLeft--;
            IRewardDistributorAuto(rdAddr).finalizeDay(day);
        }

        // discover module addresses from RD
        address rr = IRewardDistributorAuto(rdAddr).referralReward();
        address pr = IRewardDistributorAuto(rdAddr).performanceReward();
        address nr = IRewardDistributorAuto(rdAddr).nodeReward();
        address bp = IRewardDistributorAuto(rdAddr).bombPool();

        // Step 3: compute RR
        if (rr != address(0) && opsLeft > 0) {
            opsLeft--;
            IReferralRewardAuto(rr).computeDay(day, autoRRMaxUsers);
        }

        // Step 4: compute PR weights + distribute
        if (pr != address(0) && opsLeft > 0) {
            opsLeft--;
            IPerformanceRewardAuto(pr).computeWeights(day, autoPRMaxUsers);
        }
        if (pr != address(0) && opsLeft > 0) {
            opsLeft--;
            IPerformanceRewardAuto(pr).distributePending(day, autoPRMaxUsers);
        }

        // Step 5: compute NR
        if (nr != address(0) && opsLeft > 0) {
            opsLeft--;
            INodeRewardAuto(nr).computeDay(day, autoNRMaxHolders);
        }

        // Step 6: BombPool settlement (payoutDay = day + 1)
        uint256 payoutDay = day + 1;
        if (bp != address(0) && opsLeft > 0) {
            opsLeft--;
            IBombPoolAuto(bp).settleAt14(payoutDay);
        }
        if (bp != address(0) && opsLeft > 0) {
            opsLeft--;
            IBombPoolAuto(bp).settleAt18(payoutDay);
        }
        if (bp != address(0) && opsLeft > 0) {
            opsLeft--;
            IBombPoolAuto(bp).settleMinute(payoutDay);
        }

        // Step 7: release（只处理当天，避免 gas 耗尽）
        // 历史天数的 release 应该通过单独调用 releaseForDay 来处理
        if (rr != address(0) && opsLeft > 0) { opsLeft--; _releaseRR(rr, day, 2); }
        if (rr != address(0) && opsLeft > 0) { opsLeft--; _releaseRR(rr, day, 3); }
        if (pr != address(0) && opsLeft > 0) { opsLeft--; _releasePR(pr, day); }
        if (nr != address(0) && opsLeft > 0) { opsLeft--; _releaseNR(nr, day, 0); }
        if (nr != address(0) && opsLeft > 0) { opsLeft--; _releaseNR(nr, day, 1); }
        if (bp != address(0) && opsLeft > 0) { opsLeft--; _releaseBP(bp, payoutDay); }
    }
    
    /// @notice 单独释放某天的奖励（用于补发历史天数）
    /// @dev 可以多次调用，每次推进一批 offset
    function releaseForDay(uint256 day) external {
        address rdAddr = rewardReceiver;
        if (rdAddr.code.length == 0) return;
        
        address rr = IRewardDistributorAuto(rdAddr).referralReward();
        address pr = IRewardDistributorAuto(rdAddr).performanceReward();
        address nr = IRewardDistributorAuto(rdAddr).nodeReward();
        address bp = IRewardDistributorAuto(rdAddr).bombPool();
        
        if (rr != address(0)) { _releaseRR(rr, day, 2); _releaseRR(rr, day, 3); }
        if (pr != address(0)) { _releasePR(pr, day); }
        if (nr != address(0)) { _releaseNR(nr, day, 0); _releaseNR(nr, day, 1); }
        if (bp != address(0)) { _releaseBP(bp, day + 1); }
    }

    function _releaseRR(address rr, uint256 day, uint8 kind) internal {
        uint256 off = rrReleaseOffset[day][kind];
        uint256 total = IReferralRewardAuto(rr).dayWalletCount(day, kind);
        if (off >= total) return;
        uint256 limit = autoReleaseLimit;
        uint256 next = off + limit;
        if (next > total) next = total;
        IReferralRewardAuto(rr).releaseDay(day, kind, off, next - off);
        rrReleaseOffset[day][kind] = next;
    }

    function _releasePR(address pr, uint256 day) internal {
        uint256 off = prReleaseOffset[day];
        uint256 total = IPerformanceRewardAuto(pr).dayWalletCount(day);
        if (off >= total) return;
        uint256 limit = autoReleaseLimit;
        uint256 next = off + limit;
        if (next > total) next = total;
        IPerformanceRewardAuto(pr).releaseDay(day, off, next - off);
        prReleaseOffset[day] = next;
    }

    function _releaseNR(address nr, uint256 day, uint8 kind) internal {
        uint256 off = nrReleaseOffset[day][kind];
        uint256 total = INodeRewardAuto(nr).dayWalletCount(day, kind);
        if (off >= total) return;
        uint256 limit = autoReleaseLimit;
        uint256 next = off + limit;
        if (next > total) next = total;
        INodeRewardAuto(nr).releaseDay(day, kind, off, next - off);
        nrReleaseOffset[day][kind] = next;
    }

    function _releaseBP(address bp, uint256 payoutDay) internal {
        uint256 off = bpReleaseOffset[payoutDay];
        uint256 total = IBombPoolAuto(bp).dayWalletCount(payoutDay);
        if (off >= total) return;
        uint256 limit = autoReleaseLimit;
        uint256 next = off + limit;
        if (next > total) next = total;
        IBombPoolAuto(bp).releaseDay(payoutDay, off, next - off);
        bpReleaseOffset[payoutDay] = next;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address ephToken,
        address lcvToken,
        address priceOracle,
        address treasury_,
        address rewardReceiver_
    ) external initializer {
        require(owner_ != address(0), "IC: zero owner");
        require(ephToken != address(0), "IC: zero EPH");
        require(lcvToken != address(0), "IC: zero LCV");
        require(priceOracle != address(0), "IC: zero oracle");
        require(treasury_ != address(0), "IC: zero treasury");
        require(rewardReceiver_ != address(0), "IC: zero rewardReceiver");

        __Ownable_init(owner_);

        EPH = ephToken;
        LCV = lcvToken;
        oracle = IOracle(priceOracle);
        treasury = treasury_;
        rewardReceiver = rewardReceiver_;

        // 默认参数（与旧版构造函数一致）
        bondPoolBps = 9000;
        bondTreasuryBps = 1000;
        priceImpactBps = 500;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    // ========= 管理员配置 =========
    function setTreasury(address t) external onlyOwner {
        require(t != address(0), "IC: zero treasury");
        treasury = t;
        emit TreasurySet(t);
    }

    function setRewardReceiver(address r) external onlyOwner {
        require(r != address(0), "IC: zero receiver");
        rewardReceiver = r;
        emit RewardReceiverSet(r);
    }

    function setLiquidityManager(address m) external onlyOwner {
        liquidityManager = m;
        emit LiquidityManagerSet(m);
    }

    /// @notice 更新 Oracle 地址
    function setOracle(address newOracle) external onlyOwner {
        require(newOracle != address(0), "IC: zero oracle");
        oracle = IOracle(newOracle);
        emit OracleSet(newOracle);
    }

    function setPriceImpactBps(uint256 bps) external onlyOwner {
        require(bps <= 10_000, "IC: bps too big");
        priceImpactBps = bps;
        emit PriceImpactBpsSet(bps);
    }

    /**
     * @notice 设置“入金/复投 EPH 分账比例”
     * @dev poolBps+treasuryBps 必须等于 10000（100%）
     */
    function setBondSplitBps(uint256 poolBps, uint256 treasuryBps) external onlyOwner {
        require(poolBps + treasuryBps == BPS_DENOMINATOR, "IC: bad split");
        bondPoolBps = poolBps;
        bondTreasuryBps = treasuryBps;
        emit BondSplitBpsSet(poolBps, treasuryBps);
    }

    function setAuthorizedRecorder(address recorder, bool enabled) external onlyOwner {
        require(recorder != address(0), "IC: zero recorder");
        authorizedRecorders[recorder] = enabled;
        emit RecorderAuthorized(recorder, enabled);
    }

    /// @notice 方案B：设置奖励模块记账白名单
    function setRewardRecorder(address recorder, bool enabled) external onlyOwner {
        require(recorder != address(0), "IC: zero rewardRecorder");
        rewardRecorders[recorder] = enabled;
        emit RewardRecorderSet(recorder, enabled);
    }

    /// @notice ✅ 设置 UserWallet 操作合约白名单（供用户“自助授权系统合约”使用）
    function setWalletOperator(address operator, bool enabled) external onlyOwner {
        require(operator != address(0), "IC: zero operator");
        walletOperators[operator] = enabled;
        emit WalletOperatorSet(operator, enabled);
    }

    /// @notice Step2：设置 BondCore（只有 BondCore 可以调用 transferEPH）
    function setBondCore(address bc) external onlyOwner {
        require(bc != address(0), "IC: zero bondCore");
        address old = bondCore;
        bondCore = bc;
        emit BondCoreSet(old, bc);
    }

    modifier onlyBondCore() {
        require(msg.sender == bondCore, "IC: not bondCore");
        _;
    }

    /// @notice Step2：由 BondCore 调用，从 InteractionContract 把 EPH 转给 UserWallet（兑付本金/利息）
    function transferEPH(address to, uint256 amount) external onlyBondCore {
        require(to != address(0), "IC: zero to");
        if(amount > 0) {
            IERC20(EPH).safeTransfer(to, amount);
        }
    }

    // ========= 记账：当天复投 U =========
    function recordDailyReinvestU(uint256 day, uint256 amountU) external {
        require(authorizedRecorders[msg.sender] || msg.sender == owner(), "IC: not recorder");
        if(amountU > 0 ) {
            dailyReinvestU[day] += amountU;
            emit DailyReinvestURecorded(day, amountU, dailyReinvestU[day]);
        }
    }

    function currentDay() public view returns (uint256) {
        return block.timestamp / _daySeconds();
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置为更小值如 10）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400; // 默认值（主网）
        return ITimeConfigIC(timeConfig).daySeconds();
    }

    /// @notice 设置时间配置合约（测试网加速时间用）
    function setTimeConfig(address _timeConfig) external onlyOwner {
        timeConfig = _timeConfig;
        emit TimeConfigSet(_timeConfig);
    }

    // ========= T+1 兑付：买 LCV 发奖 =========
    function triggerDailyRedemption(uint256 day) external {
        require(!redeemed[day], "IC: already redeemed");
        require(block.timestamp >= (day + 1) * _daySeconds(), "IC: too early");

        uint256 amountU = dailyReinvestU[day];
        
        // ✅ 如果没有再投资，直接标记为已兑付并返回（避免 notifyDailyRewards 因 zero amount 而 revert）
        if (amountU == 0) {
            redeemed[day] = true;
            emit DailyRedemptionExecuted(day, 0, 0, 0, 0, 0, 0, 0);
            return;
        }

        // 需要发的 LCV 总量（按 U/LCV 价格换算）
        uint256 lcvPriceU = oracle.getLCVPriceUSDT(); // U/LCV
        require(lcvPriceU > 0, "IC: zero LCV price");
        uint256 requiredLCV = Math.mulDiv(amountU, 1e18, lcvPriceU);

        // 需要消耗的 EPH（按 U/EPH 价格换算）
        uint256 ephNeeded = oracle.getEPHAmountForU(amountU);

        uint256 ephToSpend = ephNeeded;
        uint256 ephToTreasury = 0;
        uint256 lcvBought = 0;

        // 控价：计算本次最多可花多少 EPH（使价格上涨 <= priceImpactBps）
        (uint256 reserveEPH, ) = _getPairReservesEPHLCV();
        uint256 ephMax = _calcEphInMax(reserveEPH, priceImpactBps);
        if (ephToSpend > ephMax) {
            ephToSpend = ephMax;
            ephToTreasury = ephNeeded - ephToSpend;
        }

        // 购买（如果 ephToSpend=0 则跳过）
        if (ephToSpend > 0) {
            require(IERC20(EPH).balanceOf(address(this)) >= ephToSpend, "IC: insufficient EPH");
            lcvBought = _buyLCVWithEPH(ephToSpend);
        }

        // 多余 EPH 入国库
        if (ephToTreasury > 0) {
            require(IERC20(EPH).balanceOf(address(this)) >= ephToTreasury, "IC: insufficient EPH for treasury");
            IERC20(EPH).safeTransfer(treasury, ephToTreasury);
        }

        // 如果买到的 LCV 不够发奖，用“预存/盈利税累计的 LCV 余额”补足；不够则撤 LP；还不够就失败
        uint256 lcvBalance = IERC20(LCV).balanceOf(address(this));
        uint256 lcvFromReserveOrLP = 0;

        if (lcvBalance < requiredLCV) {
            uint256 need = requiredLCV - lcvBalance;
            if (liquidityManager != address(0)) {
                (uint256 provided, uint256 ephFromLPToTreasury) =
                    ILiquidityManagerLike(liquidityManager).withdrawLCVForRewards(need);
                lcvFromReserveOrLP += provided;
                if (ephFromLPToTreasury > 0) {
                    // LP 撤出的 EPH 进入国库（由 LiquidityManager 执行转账；这里仅记事件）
                    // 若 LiquidityManager 不转账，可改为它转给本合约再由本合约转给 treasury。
                    // 当前最小版不强约束。
                }
                lcvBalance = IERC20(LCV).balanceOf(address(this));
            }
        }

        // 再检查是否足够
        require(IERC20(LCV).balanceOf(address(this)) >= requiredLCV, "IC: insufficient LCV for rewards");

        // 发奖（最小版：把本日应发奖的总 LCV 转给 rewardReceiver，后续由奖励模块拆分分发）
        IERC20(LCV).safeTransfer(rewardReceiver, requiredLCV);
        // ✅ 如果 rewardReceiver 是合约，要求它能接收通知（用于记录 dayPriceU/dayAvailable 等）
        // 注意：只有 requiredLCV > 0 时才调用，避免 RewardDistributor 因 zero amount 而 revert
        if (rewardReceiver.code.length > 0 && requiredLCV > 0) {
            IRewardDistributorLike(rewardReceiver).notifyDailyRewards(day, requiredLCV, lcvPriceU);
        }

        redeemed[day] = true;

        // lcvFromReserveOrLP：实际补发来自“原有余额或撤LP”我们无法精确区分，此处给出“额外兜底尝试值”
        emit DailyRedemptionExecuted(
            day,
            amountU,
            ephNeeded,
            ephToSpend,
            ephToTreasury,
            requiredLCV,
            lcvBought,
            lcvFromReserveOrLP
        );
    }

    /**
     * @notice 代理执行卖出（最小版：不做 swap，只把剩余 LCV 转到 pair）
     * @param user 用户 EOA（仅用于事件记录）
     * @param sellAmount 本次卖出总量 S（LCV）
     * @param otherUsed 本次从“其他来源”消耗的数量（先其他后 DAPP）
     * @param dappUsed 本次从“DAPP 来源”消耗的数量
     *
     * 调用约束：
     * - 必须由 UserWallet 调用（msg.sender 即 wallet）
     * - wallet 需在调用前把 sellAmount LCV 转入本合约
     */
    function executeSellForWallet(
        address user,
        uint256 sellAmount,
        uint256 otherUsed,
        uint256 dappUsed
    ) external {
        require(user != address(0), "IC: zero user");
        require(sellAmount > 0, "IC: zero sell");
        require(otherUsed + dappUsed == sellAmount, "IC: bad split");

        SellVars memory v;

        // 读取 LCVToken 上的配置（pair + 节点税接收地址）
        // 为了避免循环依赖，这里用最小接口调用
        v.pair = _pair();
        v.nodeManager = _nodeManager();
        if (v.nodeManager != address(0)) {
            // ✅ 如果配置了 NodeManager，则节点税统一进入 NodeManager（与 LCVToken 行为保持一致）
            v.bigNodeTarget = v.nodeManager;
            v.smallNodeTarget = v.nodeManager;
        } else {
            v.bigNodeTarget = _bigNodeTaxReceiver();
            v.smallNodeTarget = _smallNodeTaxReceiver();
        }

        require(v.pair != address(0), "IC: pair not set");
        require(v.bigNodeTarget != address(0) && v.smallNodeTarget != address(0), "IC: tax receivers not set");

        // 本合约必须已经收到 sellAmount
        require(IERC20(LCV).balanceOf(address(this)) >= sellAmount, "IC: insufficient LCV");

        // === 1) 先扣 3% 卖税（按 LCVToken 相同规则：大1.5% + 小1.5%，无 20% 销毁）===
        v.bigTax = (sellAmount * 15) / 1000; // 1.5%
        v.smallTax = (sellAmount * 15) / 1000; // 1.5%
        v.baseTax = v.bigTax + v.smallTax; // 3%（含舍入）
        v.netAfterBase = sellAmount - v.baseTax; // 97%（含舍入）

        // baseTax 的来源扣减顺序：先 other 后 dapp（仅用于计算“剩余净额拆分”）
        uint256 baseTaxFromOther = otherUsed < v.baseTax ? otherUsed : v.baseTax;
        uint256 baseTaxFromDapp = v.baseTax - baseTaxFromOther;

        v.otherNet = otherUsed - baseTaxFromOther;
        v.dappNet = dappUsed - baseTaxFromDapp;
        require(v.otherNet + v.dappNet == v.netAfterBase, "IC: net mismatch");

        // === 2) 再算盈利税（基数=netAfterBase）===
        // ✅ 新规则：盈利税总计 = 盈利部分的 25%，并按以下比例分配：
        // - 4% → 大节点
        // - 6% → 小节点
        // - 10% → 交互合约
        // - 5% → 黑洞
        //
        // 其他来源：100% 盈利（盈利基数 = otherNet）
        uint256 pToBig;
        uint256 pToSmall;
        uint256 pToInteraction;
        uint256 pToBurn;
        uint256 pTotal;
        (pToBig, pToSmall, pToInteraction, pToBurn, pTotal) = _splitProfitTax(v.otherNet);
        v.profitToBig = pToBig;
        v.profitToSmall = pToSmall;
        v.profitToInteraction = pToInteraction;
        v.profitToBurn = pToBurn;
        v.profitTaxTotal = pTotal;

        // DAPP 来源：只对盈利部分征税（盈利基数 = profitLcv）
        if (v.dappNet > 0) {
            uint256 currentPriceU = oracle.getLCVPriceUSDT();
            uint256 avgCostU = IUserWalletView(msg.sender).getDappAvgCostU();
            if (currentPriceU > 0 && avgCostU > 0 && currentPriceU > avgCostU) {
                uint256 profitRatioWad = Math.mulDiv((currentPriceU - avgCostU), 1e18, currentPriceU);
                uint256 profitLcv = Math.mulDiv(v.dappNet, profitRatioWad, 1e18);
                (pToBig, pToSmall, pToInteraction, pToBurn, pTotal) = _splitProfitTax(profitLcv);
                v.profitToBig += pToBig;
                v.profitToSmall += pToSmall;
                v.profitToInteraction += pToInteraction;
                v.profitToBurn += pToBurn;
                v.profitTaxTotal += pTotal;
            }
        }

        require(v.profitTaxTotal <= v.netAfterBase, "IC: profit tax too big");

        // === 3) 执行转账：基础卖税（节点税）===
        IERC20(LCV).safeTransfer(v.bigNodeTarget, v.bigTax);
        IERC20(LCV).safeTransfer(v.smallNodeTarget, v.smallTax);

        // === 4) 执行转账：盈利税分配 ===
        // - 节点部分：打到 big/small 目标（若配置了 NodeManager，则两笔都进入 NodeManager）
        // - 交互合约部分：保留在本合约（作为发奖储备）
        // - 黑洞部分：转入 BURN_ADDRESS
        if (v.profitToBig > 0) IERC20(LCV).safeTransfer(v.bigNodeTarget, v.profitToBig);
        if (v.profitToSmall > 0) IERC20(LCV).safeTransfer(v.smallNodeTarget, v.profitToSmall);
        if (v.profitToBurn > 0) IERC20(LCV).safeTransfer(_burnAddress(), v.profitToBurn);
        // profitToInteraction：留在本合约，不转账

        // === 5) 把剩余部分转给 pair（swap 后续再接）===
        v.sentToPair = v.netAfterBase - v.profitTaxTotal;
        IERC20(LCV).safeTransfer(v.pair, v.sentToPair);

        emit SellExecuted(msg.sender, user, sellAmount, v.baseTax, v.profitTaxTotal, v.sentToPair);

        // ✅ A方案：任意卖出交易顺带触发“昨天的懒结算推进”（失败不影响主交易）
        // 这里用 self-call 避免内部 revert 传播
        // solhint-disable-next-line avoid-low-level-calls
        this.autoRun(3);
    }

    function _pair() internal view returns (address) {
        return ILCVTokenView(LCV).pair();
    }

    function _bigNodeTaxReceiver() internal view returns (address) {
        return ILCVTokenView(LCV).bigNodeTaxReceiver();
    }

    function _smallNodeTaxReceiver() internal view returns (address) {
        return ILCVTokenView(LCV).smallNodeTaxReceiver();
    }

    function _burnAddress() internal view returns (address) {
        return ILCVTokenView(LCV).BURN_ADDRESS();
    }

    function _nodeManager() internal view returns (address) {
        return ILCVTokenView(LCV).nodeManager();
    }

    /**
     * @notice 把“盈利基数 profitBaseLCV”拆成 25% 税，并按 4/6/10/5 分配
     * @dev 这里用“burn = total - (big+small+interaction)”保证四项相加=总税额（避免舍入误差）
     */
    function _splitProfitTax(uint256 profitBaseLCV)
        internal
        pure
        returns (
            uint256 toBig,
            uint256 toSmall,
            uint256 toInteraction,
            uint256 toBurn,
            uint256 totalTax
        )
    {
        if (profitBaseLCV == 0) return (0, 0, 0, 0, 0);

        totalTax = (profitBaseLCV * 25) / 100;
        toBig = (profitBaseLCV * 4) / 100;
        toSmall = (profitBaseLCV * 6) / 100;
        toInteraction = (profitBaseLCV * 10) / 100;
        toBurn = totalTax - toBig - toSmall - toInteraction;
    }

    // ========= 买入 LCV（v2 现货，忽略手续费，用于 MVP） =========
    function _getPairReservesEPHLCV() internal view returns (uint256 reserveEPH, uint256 reserveLCV) {
        address p = _pair();
        require(p != address(0), "IC: pair not set");
        (uint112 r0, uint112 r1, ) = IPancakeV2PairLike(p).getReserves();
        require(r0 > 0 && r1 > 0, "IC: no liquidity");
        address t0 = IPancakeV2PairLike(p).token0();
        address t1 = IPancakeV2PairLike(p).token1();
        if (t0 == EPH && t1 == LCV) {
            reserveEPH = uint256(r0);
            reserveLCV = uint256(r1);
        } else if (t0 == LCV && t1 == EPH) {
            reserveLCV = uint256(r0);
            reserveEPH = uint256(r1);
        } else {
            revert("IC: pair token mismatch");
        }
    }

    function _calcEphInMax(uint256 reserveEPH, uint256 bps) internal pure returns (uint256) {
        // priceImpact <= bps/10000
        // 在忽略手续费的恒定乘积模型下：price' / price = (rE'/rE)^2
        // 约束：(rE'/rE)^2 <= 1 + impact  => rE'/rE <= sqrt(1+impact)
        // rE' = rE + ephInMax
        uint256 impactWad = (bps * 1e18) / 10_000; // 0.05e18 for 5%
        uint256 ratioWad = Math.sqrt((1e18 + impactWad) * 1e18); // 1e18 scale
        if (ratioWad <= 1e18) return 0;
        return Math.mulDiv(reserveEPH, (ratioWad - 1e18), 1e18);
    }

    function _buyLCVWithEPH(uint256 ephIn) internal returns (uint256 lcvOut) {
        address p = _pair();
        (uint256 reserveEPH, uint256 reserveLCV) = _getPairReservesEPHLCV();
        // PancakeSwap V2 公式（含 0.3% 手续费）：
        // lcvOut = (reserveLCV * ephIn * 997) / (reserveEPH * 1000 + ephIn * 997)
        uint256 ephInWithFee = ephIn * 997;
        lcvOut = (reserveLCV * ephInWithFee) / (reserveEPH * 1000 + ephInWithFee);
        require(lcvOut > 0, "IC: zero out");

        // 先把 EPH 转给 pair，再让 pair 把 LCV swap 给本合约
        IERC20(EPH).safeTransfer(p, ephIn);

        address t0 = IPancakeV2PairLike(p).token0();
        if (t0 == EPH) {
            // token1=LCV
            IPancakeV2PairLike(p).swap(0, lcvOut, address(this), "");
        } else {
            // token0=LCV
            IPancakeV2PairLike(p).swap(lcvOut, 0, address(this), "");
        }
    }
}


