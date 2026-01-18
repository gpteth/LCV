// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import {Math} from "@openzeppelin/contracts/utils/math/Math.sol";

import {BondPackages} from "./BondPackages.sol";
import {BondRelease} from "./BondRelease.sol";

// 时间配置接口（测试网加速时间用）
interface ITimeConfigBC {
    function daySeconds() external view returns (uint256);
}

/**
 * @title BondCore
 * @notice 债券核心（MVP）
 *
 * 这版实现目标：先把“下单→释放→提现→复投/不复投”的闭环跑通，并可写单测验证。
 * 文档里更复杂的“延迟复投惩罚、利率增长”等，我们后续再迭代。
 */
interface IAccountManager {
    function isRegistered(address user) external view returns (bool);
    function getWallet(address user) external view returns (address);
    function updateLevelOnOrder(address user, uint256 activePrincipal) external;
    function updateLevelOnExpiry(address user, uint256 activePrincipal) external;
}

interface IUserWalletBond {
    // legacy (旧“内部余额”模型)
    function deductInternalInterestU(uint256 amount) external;
    function addInternalInterestU(uint256 amount) external;
    // ✅ 新：内部本金U + 统一扣款（先本金后利息）
    function addInternalPrincipalU(uint256 amount) external;
    function deductInternalU(uint256 amount) external;
}

interface IOracleU {
    function getEPHAmountForU(uint256 amountU) external view returns (uint256);
}

/// @notice 读取 InteractionContract 的国库地址与入金/复投分账比例（bps）
interface IInteractionSplitView {
    function treasury() external view returns (address);
    function bondPoolBps() external view returns (uint256);
    function bondTreasuryBps() external view returns (uint256);
}

/// @notice InteractionContract 记账接口（用于 Step1：复投 -> 动态奖励池 U 记账）
interface IInteractionRecorder {
    function recordDailyReinvestU(uint256 day, uint256 amountU) external;
}

/// @notice Step2：InteractionContract 兑付接口
interface IInteractionPayout {
    function transferEPH(address to, uint256 amount) external;
}

/// @notice A方案：让用户的任意交易顺带推进"昨天的懒结算"
interface IAutoRunLike {
    function autoRun(uint256 maxOps) external;
    function autoRunForDay(uint256 day, uint256 maxOps) external;
    function currentDay() external view returns (uint256);
}


interface IBombPoolOrderRecorder {
    function recordOrder(address user, uint256 amountU) external;
}

contract BondCore is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;
    using Math for uint256;

    // ====== 自定义错误（节省合约大小） ======
    error NotOwner();
    error NotRegistered();
    error NoWallet();
    error InsufficientBalance();
    error InvalidAmount();
    error CooldownActive();
    error TooManyBonds();
    error CannotReinvest();
    error ICNotSet();
    error ZeroAddress();
    error ZeroAmount();
    error NoBond();
    error NoClaim();
    error BadPackage();
    error BadParams();
    error EmptyList();
    error CannotSkip();

    uint256 public constant WAD = 1e18;

    struct Bond {
        address owner;           // 订单所有者（EOA）
        uint8 packageId;         // 0/1/2
        uint256 principalU;      // 初始本金（U, 1e18）
        uint256 startTime;       // 开始时间
        uint256 dailyRateWad;    // 锁定的日利率（WAD）

        // 已领取（U）
        uint256 claimedPrincipalU;
        uint256 claimedInterestU;
    }

    // ====== 依赖 ======
    IAccountManager public accountManager;
    BondPackages public packages;
    IOracleU public oracle;
    IERC20 public EPH;

    /// @notice InteractionContract（用于记录 dailyReinvestU）
    address public interactionContract;

    /// @notice BombPool（可选）：用于记录“下单入金”事件（爆破池严格规则用）
    address public bombPool;

    // ===== B2：链上奖励统计控制器（去掉 Merkle/JSON）=====
    address public rewardsController;
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;
    /// @notice ②A：activeTotalU 不随每日释放下降；直到订单“结束并本金领完”才扣减
    mapping(address => uint256) public activeTotalU;
    /// @notice reinvest 额外计入 activeTotalU（用于 ①C：复投也计入）
    mapping(uint256 => uint256) public bondExtraActiveU;
    mapping(uint256 => bool) private _activeRemoved;

    // ====== 存储 ======
    uint256 public nextBondId = 1;
    mapping(uint256 => Bond) public bonds;
    mapping(address => uint256[]) public userBonds;

    // 风控参数（MVP 默认值按文档）
    uint256 public maxActiveBonds = 5;
    uint256 public minBondAmountU = 300e18;
    uint256 public maxBondAmountU = 1000e18;
    uint256 public bondCooldown = 60;

    mapping(address => uint256) public lastBondTime;
    mapping(address => uint256) public activeBondCount;

    // 阶段决策：0 未决 / 1 reinvest / 2 skip
    mapping(uint256 => mapping(uint256 => uint8)) public stageDecisions;
    /// @notice 复投执行时间戳：bondId => stage => timestamp（用于延迟复投惩罚）
    mapping(uint256 => mapping(uint256 => uint256)) public stageReinvestTime;
    /// @notice 复投时的天数：bondId => stage => elapsedDay（用于计算该阶段从复投那天开始的利息）
    mapping(uint256 => mapping(uint256 => uint256)) public reinvestDay;

    struct SimState {
        uint256 durationDays;
        uint256 stageCount;
        uint256 principalU;
        uint256 dailyRateWad;
        uint256 startTime;
        uint256 releasedSoFar;
        uint256 reinvestSum;        // 已生效的复投总额
        uint256 pendingReinvest;    // 待生效的复投金额（上一阶段的 reinvestAdd）
        uint256 bondId;
    }

    event BondCreated(uint256 indexed bondId, address indexed user, uint8 packageId, uint256 amountU, bool useInternal);
    event Reinvested(uint256 indexed bondId, uint256 indexed stage, uint256 reinvestU, bool useInternal);
    /// @notice 批量复投结果（用于前端：一次 tx 处理多笔订单）
    event BatchReinvested(
        address indexed user,
        uint8 indexed packageId,
        uint256 requested,
        uint256 processed,
        uint256 totalReinvestU,
        uint256 totalEphAmount,
        bool useInternal
    );
    event SkippedReinvest(uint256 indexed bondId, uint256 indexed stage);
    event ClaimedPrincipal(uint256 indexed bondId, address indexed user, uint256 amountU, uint256 ephAmount);
    event ClaimedInterest(uint256 indexed bondId, address indexed user, uint256 amountU, uint256 ephAmount);
    event BondDailyRateCorrected(uint256 indexed bondId, uint256 oldRate, uint256 newRate);
    event InteractionContractSet(address indexed oldAddr, address indexed newAddr);
    event RewardsControllerSet(address indexed oldAddr, address indexed newAddr);
    event BombPoolSet(address indexed oldAddr, address indexed newAddr);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address _accountManager,
        address _packages,
        address _oracle,
        address _eph,
        address _interactionContract
    ) external initializer {
        if (owner_ == address(0)) revert ZeroAddress();
        if (_accountManager == address(0)) revert ZeroAddress();
        if (_packages == address(0)) revert ZeroAddress();
        if (_oracle == address(0)) revert ZeroAddress();
        if (_eph == address(0)) revert ZeroAddress();
        if (_interactionContract == address(0)) revert ZeroAddress();
        __Ownable_init(owner_);
        accountManager = IAccountManager(_accountManager);
        packages = BondPackages(_packages);
        oracle = IOracleU(_oracle);
        EPH = IERC20(_eph);
        interactionContract = _interactionContract;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    // =========================
    // 管理员参数
    // =========================
    function setMaxActiveBonds(uint256 v) external onlyOwner {
        if (v == 0) revert ZeroAmount();
        maxActiveBonds = v;
    }

    function setBondAmountLimits(uint256 minU, uint256 maxU) external onlyOwner {
        if (minU == 0 || maxU < minU) revert BadParams();
        minBondAmountU = minU;
        maxBondAmountU = maxU;
    }

    function setBondCooldown(uint256 cooldownSeconds) external onlyOwner {
        if (cooldownSeconds > 300) revert BadParams();
        bondCooldown = cooldownSeconds;
    }

    function setInteractionContract(address ic) external onlyOwner {
        if (ic == address(0)) revert ZeroAddress();
        address old = interactionContract;
        interactionContract = ic;
        emit InteractionContractSet(old, ic);
    }

    function setRewardsController(address rc) external onlyOwner {
        if (rc == address(0)) revert ZeroAddress();
        address old = rewardsController;
        rewardsController = rc;
        emit RewardsControllerSet(old, rc);
    }

    /// @notice Admin: 修复 activeTotalU（用于数据迁移或修复）
    function adminFixActiveTotalU(address user, uint256 amount) external onlyOwner {
        activeTotalU[user] = amount;
    }

    /// @notice Admin: 批量修复 activeTotalU
    function adminBatchFixActiveTotalU(address[] calldata users, uint256[] calldata amounts) external onlyOwner {
        require(users.length == amounts.length, "BC: length mismatch");
        for (uint256 i = 0; i < users.length; i++) {
            activeTotalU[users[i]] = amounts[i];
        }
    }

    function setBombPool(address bp) external onlyOwner {
        address old = bombPool;
        bombPool = bp;
        emit BombPoolSet(old, bp);
    }

    /// @notice 设置时间配置合约（测试网加速时间用）
    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    /// @notice 设置价格预言机
    function setOracle(address _oracle) external onlyOwner {
        if (_oracle == address(0)) revert ZeroAddress();
        oracle = IOracleU(_oracle);
    }

    /// @notice 设置 EPH 代币地址
    function setEPH(address _eph) external onlyOwner {
        if (_eph == address(0)) revert ZeroAddress();
        EPH = IERC20(_eph);
    }

    /// @notice 修正历史订单的日利率（仅限管理员）
    /// @dev 用于修复因利率增长逻辑 bug 导致的历史订单利率不正确
    /// @param bondId 订单ID
    /// @param newDailyRateWad 新的日利率（WAD格式，如 1.4% = 14e15）
    function correctBondDailyRate(uint256 bondId, uint256 newDailyRateWad) external onlyOwner {
        Bond storage b = bonds[bondId];
        if (b.owner == address(0)) revert NoBond();
        if (newDailyRateWad == 0) revert ZeroAmount();
        
        uint256 oldRate = b.dailyRateWad;
        b.dailyRateWad = newDailyRateWad;
        
        emit BondDailyRateCorrected(bondId, oldRate, newDailyRateWad);
    }

    /// @notice 批量修正历史订单的日利率（仅限管理员）
    /// @param bondIds 订单ID数组
    /// @param newDailyRateWad 新的日利率（所有订单统一修正为这个利率）
    function batchCorrectBondDailyRate(uint256[] calldata bondIds, uint256 newDailyRateWad) external onlyOwner {
        if (newDailyRateWad == 0) revert ZeroAmount();
        for (uint256 i = 0; i < bondIds.length; i++) {
            uint256 bondId = bondIds[i];
            Bond storage b = bonds[bondId];
            if (b.owner == address(0)) continue;
            
            uint256 oldRate = b.dailyRateWad;
            b.dailyRateWad = newDailyRateWad;
            
            emit BondDailyRateCorrected(bondId, oldRate, newDailyRateWad);
        }
    }

    /// @notice 获取一天的秒数（主网 86400，测试网可配置）
    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigBC(timeConfig).daySeconds();
    }

    // =========================
    // 查询（前端友好）
    // =========================
    function getActiveBonds(address user) external view returns (uint256[] memory ids) {
        uint256[] memory all = userBonds[user];
        // 简化：MVP 直接返回全量（前端可按是否到期过滤）
        return all;
    }

    /**
     * @notice 批量获取用户债券完整信息（前端优化：减少 RPC 调用）
     * @param user 用户地址
     * @return ids 债券 ID 数组
     * @return details 债券详情数组
     * @return claimablePrincipal 可领本金数组
     * @return claimableInterest 可领利息数组
     * @return canReinvestFlags 是否可复投数组
     * @return reinvestAmounts 可复投金额数组
     * @return reinvestStages 复投阶段数组
     */
    function getUserBondsFullInfo(address user) external view returns (
        uint256[] memory ids,
        Bond[] memory details,
        uint256[] memory claimablePrincipal,
        uint256[] memory claimableInterest,
        bool[] memory canReinvestFlags,
        uint256[] memory reinvestAmounts,
        uint256[] memory reinvestStages
    ) {
        ids = userBonds[user];
        uint256 len = ids.length;
        
        details = new Bond[](len);
        claimablePrincipal = new uint256[](len);
        claimableInterest = new uint256[](len);
        canReinvestFlags = new bool[](len);
        reinvestAmounts = new uint256[](len);
        reinvestStages = new uint256[](len);
        
        for (uint256 i = 0; i < len; i++) {
            uint256 bondId = ids[i];
            Bond memory b = bonds[bondId];
            details[i] = b;
            
            // 可领取金额
            if (b.owner != address(0)) {
                uint256 rp = _releasedPrincipalU(bondId);
                uint256 ri = _releasedInterestU(bondId);
                claimablePrincipal[i] = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
                claimableInterest[i] = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
                
                // 复投状态
                (bool ok, uint256 reinvestU, uint256 stage) = this.canReinvest(bondId);
                canReinvestFlags[i] = ok;
                reinvestAmounts[i] = reinvestU;
                reinvestStages[i] = stage;
            }
        }
    }

    function getCooldownRemaining(address user) external view returns (uint256) {
        uint256 t = lastBondTime[user];
        if (t == 0) return 0;
        uint256 end = t + bondCooldown;
        if (block.timestamp >= end) return 0;
        return end - block.timestamp;
    }

    function canCreateBond(address user, uint256 amountU) external view returns (bool ok, string memory reason) {
        if (!accountManager.isRegistered(user)) return (false, "Not registered");
        // ✅ 修复：使用实时计算的未到期订单数，而不是 activeBondCount
        if (_countActiveBonds(user) >= maxActiveBonds) return (false, "Too many active bonds");
        if (amountU < minBondAmountU) return (false, "Amount too low");
        if (amountU > maxBondAmountU) return (false, "Amount too high");
        uint256 t = lastBondTime[user];
        if (t != 0 && block.timestamp < t + bondCooldown) return (false, "Cooldown");
        return (true, "");
    }

    /**
     * @notice 实时计算用户的未到期订单数
     * @dev 遍历用户所有债券，统计未到期的数量
     */
    function _countActiveBonds(address user) internal view returns (uint256 count) {
        uint256[] memory ids = userBonds[user];
        for (uint256 i = 0; i < ids.length; i++) {
            Bond memory b = bonds[ids[i]];
            if (b.owner != user) continue;
            
            uint256 durationDays = _durationDays(b.packageId);
            uint256 elapsedDays = BondRelease.elapsedDays(b.startTime, block.timestamp, _daySeconds());
            
            // 未到期 = 经过天数 < 套餐总天数
            if (elapsedDays < durationDays) {
                count++;
            }
        }
    }

    /**
     * @notice 查询用户当前未到期订单数（供前端使用）
     */
    function getActiveBondCount(address user) external view returns (uint256) {
        return _countActiveBonds(user);
    }

    /**
     * @notice ✅ 累计投资本金（历史总投入，不会因领取而减少）
     * @dev 遍历用户所有债券的 principalU + bondExtraActiveU 求和
     * @param user 用户地址
     * @return totalU 累计投资本金（18位小数）
     */
    function getTotalInvestedU(address user) external view returns (uint256 totalU) {
        uint256[] memory ids = userBonds[user];
        for (uint256 i = 0; i < ids.length; i++) {
            Bond memory b = bonds[ids[i]];
            if (b.owner != user) continue;
            // 初始本金 + 复投金额（历史累计，不会减少）
            totalU += b.principalU + bondExtraActiveU[ids[i]];
        }
    }

    /**
     * @notice ✅ 实时计算用户"未到期订单"的业绩总额（供前端"我的社区-个人债券业绩"使用）
     * @dev 只统计未到期订单的 (初始本金 + 复投金额)，到期订单不计入
     * @param user 用户地址
     * @return performanceU 未到期订单业绩总额（18位小数）
     */
    function getActivePerformanceU(address user) external view returns (uint256 performanceU) {
        uint256[] memory ids = userBonds[user];
        for (uint256 i = 0; i < ids.length; i++) {
            Bond memory b = bonds[ids[i]];
            if (b.owner != user) continue;
            
            uint256 durationDays = _durationDays(b.packageId);
            uint256 elapsedDays = BondRelease.elapsedDays(b.startTime, block.timestamp, _daySeconds());
            
            // 只统计未到期订单
            if (elapsedDays < durationDays) {
                // 初始本金 + 复投金额
                performanceU += b.principalU + bondExtraActiveU[ids[i]];
            }
        }
    }

    // =========================
    // 下单
    // =========================
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256 bondId) {
        if (!accountManager.isRegistered(msg.sender)) revert NotRegistered();
        // ✅ 修复：使用实时计算的未到期订单数
        if (_countActiveBonds(msg.sender) >= maxActiveBonds) revert TooManyBonds();
        if (amountU < minBondAmountU) revert InvalidAmount();
        if (amountU > maxBondAmountU) revert InvalidAmount();
        // ✅ 首单不应该被 cooldown 卡住：只有当 lastBondTime!=0 时才检查冷却
        uint256 last = lastBondTime[msg.sender];
        if (last != 0 && block.timestamp < last + bondCooldown) revert CooldownActive();
        if (packageId >= 3) revert BadPackage();

        // ✅ 利率增长规则：从“全网第一次入金”开始计时（只会成功一次）
        // 注意：BondPackages 会按当前时间动态返回 dailyRateWad；BondCore 会把它锁进订单，保证“只对新下单生效”
        packages.startLaunchIfNeeded();

        BondPackages.Package memory p = packages.getPackage(packageId);
        if (amountU < p.minAmountU) revert InvalidAmount();

        // 支付：
        // - useInternal=true：✅ “合约钱包未领取余额”模型
        //   - 用户先在 UserWallet 授权 BondCore（一次）
        //   - 本合约会先把用户当前“可领取本金/利息(U)”自动转入 UserWallet 内部余额
        //   - 再从 UserWallet 内部余额扣款（先本金，不够再扣利息）
        // - useInternal=false：从用户 EOA 转 EPH（需要 approve）
        if (useInternal) {
            address wallet = accountManager.getWallet(msg.sender);
            if (wallet == address(0)) revert NoWallet();
            _syncClaimablesToWalletInternal(msg.sender, wallet);
            IUserWalletBond(wallet).deductInternalU(amountU);
        } else {
            uint256 ephAmount = oracle.getEPHAmountForU(amountU);
            if (ephAmount == 0) revert ZeroAmount();
            // ✅ 按需求：入金 EPH 90% 留交互合约（兑付池），10% 打到国库（owner 可调 bps）
            address ic = interactionContract;
            if (ic == address(0)) revert ICNotSet();
            IInteractionSplitView v = IInteractionSplitView(ic);
            address t = v.treasury();
            if (t == address(0)) revert ZeroAddress();

            uint256 poolBps = v.bondPoolBps();
            uint256 poolPart = Math.mulDiv(ephAmount, poolBps, 10_000);
            uint256 trePart = ephAmount - poolPart;

            if (poolPart > 0) EPH.safeTransferFrom(msg.sender, ic, poolPart);
            if (trePart > 0) EPH.safeTransferFrom(msg.sender, t, trePart);
        }

        bondId = nextBondId++;
        bonds[bondId] = Bond({
            owner: msg.sender,
            packageId: packageId,
            principalU: amountU,
            startTime: block.timestamp,
            dailyRateWad: p.dailyRateWad,
            claimedPrincipalU: 0,
            claimedInterestU: 0
        });
        userBonds[msg.sender].push(bondId);
        activeBondCount[msg.sender] += 1;
        lastBondTime[msg.sender] = block.timestamp;

        emit BondCreated(bondId, msg.sender, packageId, amountU, useInternal);

        activeTotalU[msg.sender] += amountU;

        _recordBombOrder(msg.sender, amountU);

        accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);

        // ✅ A方案：下单也顺带推进"昨天"的懒结算（临时禁用）
        // _triggerAutoRun();
    }

    /// @notice 读取“合约钱包未领取余额(U)”=当前可领取本金+可领取利息（用于前端显示/校验）
    function getInternalBalanceU(address user) external view returns (uint256 principalU, uint256 interestU, uint256 totalU) {
        uint256[] memory ids = userBonds[user];
        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond memory b = bonds[bondId];
            if (b.owner != user) continue;
            uint256 rp = _releasedPrincipalU(bondId);
            uint256 cp = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
            principalU += cp;
            uint256 ri = _releasedInterestU(bondId);
            uint256 ci = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
            interestU += ci;
        }
        totalU = principalU + interestU;
    }

    /// @dev 把“当前可领取本金/利息(U)”自动转入 UserWallet 内部余额（U 记账）
    /// - 目的：useInternal=true 时，用户无需先点领取/转入按钮；但仍需要用户授权 BondCore 操作 UserWallet
    /// - 注意：这一步会更新本合约的 claimed*，避免后续重复转入/重复领取
    function _syncClaimablesToWalletInternal(address user, address wallet) internal returns (uint256 principalU, uint256 interestU) {
        uint256[] memory ids = userBonds[user];
        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond storage b = bonds[bondId];
            if (b.owner != user) continue;

            // principal
            uint256 rp = _releasedPrincipalU(bondId);
            uint256 cp = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
            if (cp > 0) {
                b.claimedPrincipalU += cp;
                principalU += cp;
                IUserWalletBond(wallet).addInternalPrincipalU(cp);
                _maybeDecreaseActiveCount(bondId);
            }

            // interest
            uint256 ri = _releasedInterestU(bondId);
            uint256 ci = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
            if (ci > 0) {
                b.claimedInterestU += ci;
                interestU += ci;
                IUserWalletBond(wallet).addInternalInterestU(ci);
            }
        }
    }

    /**
     * @dev 从可领取余额扣款：优先从利息扣，不够再从本金扣
     * @param bondId 债券ID
     * @param amountU 需要扣除的金额（U）
     */
    function _deductFromClaimable(uint256 bondId, uint256 amountU) internal {
        Bond storage b = bonds[bondId];
        
        // 计算可领取的利息和本金
        uint256 releasedI = _releasedInterestU(bondId);
        uint256 claimableI = releasedI > b.claimedInterestU ? releasedI - b.claimedInterestU : 0;
        
        uint256 releasedP = _releasedPrincipalU(bondId);
        uint256 claimableP = releasedP > b.claimedPrincipalU ? releasedP - b.claimedPrincipalU : 0;
        
        if (claimableI + claimableP < amountU) revert InsufficientBalance();
        
        uint256 remaining = amountU;
        
        // 1. 优先从利息扣
        if (remaining > 0 && claimableI > 0) {
            uint256 deduct = remaining > claimableI ? claimableI : remaining;
            b.claimedInterestU += deduct;
            remaining -= deduct;
        }
        
        // 2. 不够再从本金扣
        if (remaining > 0) {
            b.claimedPrincipalU += remaining;
            _maybeDecreaseActiveCount(bondId);
        }
    }

    // =========================
    // 释放/可领取计算
    // =========================
    function _durationDays(uint8 packageId) internal view returns (uint256) {
        BondPackages.Package memory p = packages.getPackage(packageId);
        return uint256(p.durationDays);
    }

    /// =========================================
    /// 释放公式（按文档“完整公式”实现 30/60 天分阶段）
    /// =========================================

    function _stageCount(uint256 durationDays) internal pure returns (uint256) {
        // 10天=1阶段；30天=3阶段；60天=6阶段
        return durationDays / 10;
    }

    function _elapsedDaysCapped(uint256 startTime, uint256 durationDays) internal view returns (uint256) {
        uint256 e = BondRelease.elapsedDays(startTime, block.timestamp, _daySeconds());
        if (e > durationDays) e = durationDays;
        return e;
    }

    /**
     * @notice 计算某个阶段（stage=1..stageCount）的“理论复投金额”（=该阶段利息总额 * 50%）
     * @dev 该值会依赖“上一阶段是否延迟复投/skip”，因此需要顺序模拟到该阶段。
     */
    function _reinvestUForStage(uint256 bondId, uint256 stage) internal view returns (uint256) {
        (uint256[] memory stageInterestTotal, ) = _simulateSchedule(bondId);
        if (stage == 0 || stage > stageInterestTotal.length) return 0;
        if (stageDecisions[bondId][stage] != 1) return 0;
        return stageInterestTotal[stage - 1] / 2;
    }

    /**
     * @notice 按文档公式“顺序模拟”所有阶段，得到每阶段的：
     * - stagePrincipalDaily（用于阶段内按天释放本金）
     * - stageInterestTotal（该阶段实际产生的利息总额，含延迟惩罚/skip）
     *
     * 初学者提示：这里用“从第1阶段算到最后阶段”的方式，避免写错复杂公式。
     */
    /// @dev 原始模拟函数，用于利息计算等场景
    function _simulateSchedule(uint256 bondId)
        internal
        view
        returns (uint256[] memory stageInterestTotal, uint256[] memory stageReleasedTotal)
    {
        return _simulateScheduleForDay(bondId, type(uint256).max);
    }
    
    /// @dev 模拟函数，支持指定有效天数
    /// @param effectiveDay 只有复投日 < effectiveDay 的复投才纳入计算
    /// @notice 用于解决"复投当天不应该影响已释放本金"的问题
    function _simulateScheduleForDay(uint256 bondId, uint256 effectiveDay)
        internal
        view
        returns (uint256[] memory stageInterestTotal, uint256[] memory stageReleasedTotal)
    {
        Bond memory b = bonds[bondId];
        uint256 durationDays = _durationDays(b.packageId);
        uint256 n = _stageCount(durationDays);
        stageInterestTotal = new uint256[](n);
        stageReleasedTotal = new uint256[](n);

        // 10天套餐：只有一阶段
        if (b.packageId == 0) {
            stageReleasedTotal[0] = b.principalU;
            stageInterestTotal[0] = b.principalU.mulDiv(b.dailyRateWad, WAD) * 10;
            return (stageInterestTotal, stageReleasedTotal);
        }

        SimState memory st = SimState({
            durationDays: durationDays,
            stageCount: n,
            principalU: b.principalU,
            dailyRateWad: b.dailyRateWad,
            startTime: b.startTime,
            releasedSoFar: 0,
            reinvestSum: 0,
            pendingReinvest: 0,
            bondId: bondId
        });

        for (uint256 s = 1; s <= n; s++) {
            (uint256 dailyPrincipal, uint256 stageInterest, uint256 stageReleasedFull, uint256 reinvestAdd) =
                _computeStageForDay(st, s, effectiveDay);

            stageReleasedTotal[s - 1] = stageReleasedFull;
            stageInterestTotal[s - 1] = stageInterest;

            st.releasedSoFar += stageReleasedFull;
            
            // ✅ 修复：正确处理待生效的复投
            // reinvestAdd 成为下一阶段的 pendingReinvest
            // pendingReinvest 在延迟复投场景中使用后才加入 reinvestSum
            st.pendingReinvest = reinvestAdd;
        }
    }

    function _computeStage(SimState memory st, uint256 s)
        internal
        view
        returns (uint256 dailyPrincipal, uint256 stageInterestTotal, uint256 stageReleasedFull, uint256 reinvestAdd)
    {
        return _computeStageForDay(st, s, type(uint256).max);
    }
    
    /// @dev 计算阶段释放，考虑复投时间
    /// @param effectiveDay 只有复投日 < effectiveDay 的复投才纳入计算
    function _computeStageForDay(SimState memory st, uint256 s, uint256 effectiveDay)
        internal
        view
        returns (uint256 dailyPrincipal, uint256 stageInterestTotal, uint256 stageReleasedFull, uint256 reinvestAdd)
    {
        uint256 remainingDays = st.durationDays - (s - 1) * 10;
        if (remainingDays == 0) return (0, 0, 0, 0); // 边界保护
        
        // ✅ 安全计算：防止下溢
        uint256 totalPool = st.principalU + st.reinvestSum;
        uint256 currentPrincipal = totalPool > st.releasedSoFar ? totalPool - st.releasedSoFar : 0;
        if (currentPrincipal == 0) return (0, 0, 0, 0); // 本金已耗尽
        
        uint256 stageStartDay = (s - 1) * 10;

        // 获取上一阶段的复投日（用于判断是否延迟复投）
        uint256 prevReinvestDayNum = s > 1 ? reinvestDay[st.bondId][s - 1] : 0;
        
        // ✅ 修复：只有复投日 < effectiveDay 的复投才生效
        // 这确保了"复投当天不影响已释放本金"
        bool prevReinvestEffective = s > 1 && 
            stageDecisions[st.bondId][s - 1] == 1 && 
            prevReinvestDayNum > 0 && 
            prevReinvestDayNum < effectiveDay;
        
        // 检查是否有延迟复投（复投日在本阶段内，即超过上一阶段结束日）
        bool hasDelayedReinvest = prevReinvestEffective && 
            prevReinvestDayNum > stageStartDay && 
            prevReinvestDayNum < stageStartDay + 10;

        if (hasDelayedReinvest) {
            // ✅ 延迟复投场景：
            // 例如：第2阶段应在第20天末复投，若在第26天复投（reinvestDay=26），则：
            // - 第21~26天无利息（延迟期 = 6天，包括复投当天）
            // - 第27~30天有利息（复投后第二天开始有利息）
            // 
            // 无利息天数 = 复投日 - 阶段开始日 = 26 - 20 = 6
            // 有利息天数 = 10 - 6 = 4
            uint256 prevStageEndDay = (s - 1) * 10; // 第2阶段结束于第20天
            uint256 daysWithOldRate = prevReinvestDayNum > prevStageEndDay ? 
                prevReinvestDayNum - prevStageEndDay : 0;  // ✅ 修复：去掉 -1，复投当天也无利息
            if (daysWithOldRate > 10) daysWithOldRate = 10;  // 最多10天
            
            // ✅ 修复：使用 pendingReinvest（上一阶段的 reinvestAdd）作为本次复投金额
            // 这确保了阶段2使用阶段1的复投金额，阶段5使用阶段4的复投金额
            uint256 prevStageReinvest = st.pendingReinvest;
            
            // 将待生效的复投加入已生效总额
            st.reinvestSum += st.pendingReinvest;
            st.pendingReinvest = 0;
            
            // 本金池不包含待生效的复投，因为它还没有加入 reinvestSum
            uint256 principalBeforeReinvest = currentPrincipal;
            
            if (principalBeforeReinvest == 0) {
                stageReleasedFull = currentPrincipal;
                return (0, 0, stageReleasedFull, 0);
            }
            uint256 dailyPrincipalBefore = principalBeforeReinvest / remainingDays;
            uint256 releasedBefore = dailyPrincipalBefore * daysWithOldRate;
            
            // 复投后第二天起的本金池 = 复投前本金 - 已释放 + 复投金额
            uint256 poolPlusReinvest = principalBeforeReinvest + prevStageReinvest;
            uint256 principalAfterReinvest = poolPlusReinvest > releasedBefore ? poolPlusReinvest - releasedBefore : 0;
            uint256 remainingDaysAfter = remainingDays - daysWithOldRate;
            
            // 复投后第二天起的每日本金
            uint256 dailyPrincipalAfter = remainingDaysAfter > 0 ? principalAfterReinvest / remainingDaysAfter : 0;
            uint256 daysWithNewRate = 10 - daysWithOldRate;
            uint256 releasedAfter = dailyPrincipalAfter * daysWithNewRate;
            
            stageReleasedFull = releasedBefore + releasedAfter;
            dailyPrincipal = dailyPrincipalAfter; // 返回复投后的 dailyPrincipal
            
            // 利息计算：复投后第二天起才有利息
            stageInterestTotal = principalAfterReinvest.mulDiv(st.dailyRateWad, WAD) * daysWithNewRate;
            
            // ✅ 注意：prevStageReinvest 已经在上一阶段的 reinvestAdd 中计算过了
            // 所以这里只需要计算本阶段的复投（如果有的话）
            // ✅ 修复：只有复投日 < effectiveDay 的复投才纳入
            uint256 currentReinvestDay = reinvestDay[st.bondId][s];
            if (s < st.stageCount && stageDecisions[st.bondId][s] == 1 && 
                currentReinvestDay > 0 && currentReinvestDay < effectiveDay) {
                reinvestAdd = stageInterestTotal / 2;
            } else {
                reinvestAdd = 0;
            }
            return (dailyPrincipal, stageInterestTotal, stageReleasedFull, reinvestAdd);
        } else {
            // 正常场景（准时复投或没有延迟复投）：整个阶段使用同一个 dailyPrincipal
            // ✅ 修复：将待生效的复投加入已生效总额
            // 这确保了准时复投后，下一阶段的本金池包含上一阶段的复投金额
            if (st.pendingReinvest > 0) {
                st.reinvestSum += st.pendingReinvest;
                st.pendingReinvest = 0;
                // 重新计算本金池（包含刚生效的复投）
                uint256 totalPool = st.principalU + st.reinvestSum;
                currentPrincipal = totalPool > st.releasedSoFar ? totalPool - st.releasedSoFar : 0;
            }
            dailyPrincipal = currentPrincipal / remainingDays;
            stageReleasedFull = dailyPrincipal * 10;
            stageInterestTotal = _computeStageInterest(st, s, currentPrincipal, dailyPrincipal);
        }

        // 最后一轮不复投
        // ✅ 修复：只有复投日 < effectiveDay 的复投才纳入
        uint256 currentReinvestDay = reinvestDay[st.bondId][s];
        if (s < st.stageCount && stageDecisions[st.bondId][s] == 1 && 
            currentReinvestDay > 0 && currentReinvestDay < effectiveDay) {
            if (stageInterestTotal > 0) {
                // 正常情况：使用当阶段利息的一半
                reinvestAdd = stageInterestTotal / 2;
            } else {
                // ✅ 补复投场景：当阶段没利息，使用实际复投金额
                // 实际复投金额 = bondExtraActiveU - 已模拟的复投金额
                uint256 totalReinvest = bondExtraActiveU[st.bondId];
                uint256 simulatedReinvest = st.reinvestSum + st.pendingReinvest;
                if (totalReinvest > simulatedReinvest) {
                    reinvestAdd = totalReinvest - simulatedReinvest;
                } else {
                    reinvestAdd = 0;
                }
            }
        } else {
            reinvestAdd = 0;
        }
    }
    
    /// @dev 获取某阶段的模拟利息（用于计算复投金额）
    function _getSimulatedStageInterest(SimState memory st, uint256 stage) internal view returns (uint256) {
        if (stage == 1) {
            return st.principalU.mulDiv(st.dailyRateWad, WAD) * 10;
        }
        // 简化：返回基于初始本金的利息
        return st.principalU.mulDiv(st.dailyRateWad, WAD) * 10;
    }

    function _computeStageInterest(SimState memory st, uint256 s, uint256 currentPrincipal, uint256 dailyPrincipal)
        internal
        view
        returns (uint256)
    {
        if (s == 1) {
            return st.principalU.mulDiv(st.dailyRateWad, WAD) * 10;
        }

        // 若上一阶段被 skip（没复投），则本阶段无利息
        // 但不影响更后面的阶段（如果用户后续又复投了）
        if (_hasSkipBefore(st.bondId, s - 1)) return 0;

        uint256 delayDays = _delayDaysForStage(st.bondId, st.startTime, s);
        if (delayDays >= 10) return 0;

        uint256 interestDays = 10 - delayDays;
        // ✅ 安全计算：防止下溢
        uint256 releasedDuringDelay = dailyPrincipal * delayDays;
        uint256 principalForInterest = currentPrincipal > releasedDuringDelay ? currentPrincipal - releasedDuringDelay : 0;
        if (principalForInterest == 0) return 0;
        uint256 dailyInterest = principalForInterest.mulDiv(st.dailyRateWad, WAD);
        return dailyInterest * interestDays;
    }

    /**
     * @notice 检查上一阶段是否跳过复投
     * @dev 只检查上一阶段（不是所有前序阶段），因为用户可以在后续阶段恢复复投
     * @dev 例如：阶段2跳过，阶段4复投后，阶段5应该恢复产生利息
     */
    function _hasSkipBefore(uint256 bondId, uint256 prevStage) internal view returns (bool) {
        // 只检查上一阶段是否复投，不检查所有前序阶段
        // 这样允许用户在跳过某些阶段后，通过后续复投恢复利息
        if (prevStage == 0) return false;
        return stageDecisions[bondId][prevStage] != 1;
    }

    /**
     * @notice 计算本阶段的 delayDays（用于利息惩罚）
     * @dev s 表示当前阶段（>=2），惩罚来自"上一阶段在本阶段内延迟复投"
     * @dev 延迟天数 = 复投日 - 上一阶段结束日（即本阶段开始日）
     * @dev 例如：30天套餐第1阶段应在第10天末复投，若在第12天末复投（reinvestDay=13），则延迟2天
     *      - 第11、12天无利息（延迟期）
     *      - 第13~20天有利息（复投当天开始有利息）
     */
    function _delayDaysForStage(uint256 bondId, uint256 /*startTime*/, uint256 stage) internal view returns (uint256) {
        // stage2 的惩罚来自 stage1 的复投时间
        uint256 prevStage = stage - 1;
        if (stageDecisions[bondId][prevStage] != 1) {
            // 未复投（未决或 skip）：由 _hasSkipBefore 处理；这里不再额外惩罚
            return 0;
        }
        
        // ✅ 修复：使用 reinvestDay 来计算延迟天数
        uint256 reinvestDayNum = reinvestDay[bondId][prevStage];
        if (reinvestDayNum == 0) return 0; // 无记录，视为准时
        
        // 上一阶段结束日 = prevStage * 10（第1阶段结束于第10天）
        uint256 prevStageEndDay = prevStage * 10; // stage=2 → prevStage=1 → 第10天
        
        if (reinvestDayNum <= prevStageEndDay) return 0; // 准时或提前复投
        
        // ✅ 延迟天数 = 复投日 - 上一阶段结束日 - 1
        // 例如：reinvestDay=13，prevStageEndDay=10，延迟 = 13 - 10 - 1 = 2 天
        // 复投当天开始有利息，所以延迟天数不包括复投当天
        uint256 d = reinvestDayNum - prevStageEndDay;
        if (d > 0) d -= 1; // 复投当天开始有利息
        if (d > 10) d = 10;
        return d;
    }

    function _releasedPrincipalU(uint256 bondId) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        uint256 durationDays = _durationDays(b.packageId);
        uint256 e = _elapsedDaysCapped(b.startTime, durationDays);

        // 10天套餐：等同线性释放
        if (b.packageId == 0) {
            return BondRelease.releasedPrincipalLinear(b.principalU, b.startTime, block.timestamp, durationDays, _daySeconds());
        }

        // ✅ 按文档公式计算：
        // 阶段N的本金基数 = 初始本金 - 累计已释放本金 + 累计复投金额
        // 阶段N的日释本金 = 本金基数 / 剩余天数
        return _releasedPrincipalByDocFormula(bondId, b, durationDays, e);
    }
    
    /// @notice 按文档公式计算本金释放
    /// @dev 文档公式：
    ///   阶段1：日释本金 = 初始本金 / 总天数
    ///   阶段2：本金基数 = 初始本金 - 阶段1释放 + 复投1，日释本金 = 本金基数 / 剩余天数
    ///   阶段3：本金基数 = 上阶段基数 - 阶段2释放 + 复投2，日释本金 = 本金基数 / 剩余天数
    function _releasedPrincipalByDocFormula(
        uint256 bondId, 
        Bond memory b, 
        uint256 durationDays, 
        uint256 elapsedDays
    ) internal view returns (uint256) {
        if (elapsedDays == 0) return 0;
        
        uint256 stageCount = durationDays / 10;
        uint256 releasedU = 0;
        
        // 计算每个阶段的本金基数和释放量
        uint256 principalBase = b.principalU;  // 当前阶段的本金基数
        uint256 cumulativeReleased = 0;        // 累计已释放本金
        uint256 cumulativeReinvest = 0;        // 累计复投金额
        
        for (uint256 stage = 1; stage <= stageCount; stage++) {
            uint256 stageStartDay = (stage - 1) * 10;
            uint256 stageEndDay = stage * 10;
            uint256 remainingDays = durationDays - stageStartDay;
            
            // 如果还没到这个阶段，退出
            if (elapsedDays <= stageStartDay) break;
            
            // 计算本阶段的本金基数
            // 公式：本金基数 = 初始本金 - 累计已释放 + 累计复投
            principalBase = b.principalU + cumulativeReinvest;
            if (principalBase > cumulativeReleased) {
                principalBase = principalBase - cumulativeReleased;
            } else {
                principalBase = 0;
            }
            
            // 计算本阶段的日释本金
            uint256 dailyRelease = remainingDays > 0 ? principalBase / remainingDays : 0;
            
            // 计算本阶段实际经过的天数
            uint256 daysInStage;
            if (elapsedDays >= stageEndDay) {
                daysInStage = 10;  // 完整阶段
            } else {
                daysInStage = elapsedDays - stageStartDay;  // 部分阶段
            }
            
            // 本阶段释放的本金
            uint256 stageReleased = dailyRelease * daysInStage;
            releasedU += stageReleased;
            
            // 更新累计已释放（用于下一阶段计算）
            // 注意：这里用完整阶段的释放量，因为下一阶段的基数是基于完整阶段计算的
            uint256 fullStageReleased = dailyRelease * 10;
            cumulativeReleased += fullStageReleased;
            
            // 检查本阶段是否有复投（复投在阶段末生效，影响下一阶段）
            if (stage < stageCount && stageDecisions[bondId][stage] == 1) {
                // 获取本阶段的复投金额
                uint256 reinvestAmount = _getActualReinvestAmountForStage(bondId, b, stage, principalBase);
                cumulativeReinvest += reinvestAmount;
            }
        }
        
        return releasedU;
    }
    
    /// @notice 获取某阶段的实际复投金额（基于当时的本金基数）
    /// @dev 复投金额 = 本阶段利息 × 50%
    /// @dev 本阶段利息 = 本金基数 × 日利率 × 10天
    function _getActualReinvestAmountForStage(
        uint256 bondId, 
        Bond memory b, 
        uint256 stage,
        uint256 principalBase
    ) internal view returns (uint256) {
        // 如果没有复投记录，返回0
        if (stageDecisions[bondId][stage] != 1) return 0;
        
        // 本阶段利息 = 本金基数 × 日利率 × 10天
        uint256 stageInterest = principalBase.mulDiv(b.dailyRateWad, WAD) * 10;
        
        // 复投金额 = 利息 × 50%
        return stageInterest / 2;
    }
    
    /// @notice 获取某阶段的实际复投金额（旧版本，保留兼容）
    function _getReinvestAmount(uint256 bondId, uint256 stage) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        
        // 计算到该阶段时的本金基数
        uint256 durationDays = _durationDays(b.packageId);
        uint256 principalBase = b.principalU;
        uint256 cumulativeReleased = 0;
        uint256 cumulativeReinvest = 0;
        
        for (uint256 s = 1; s <= stage; s++) {
            uint256 stageStartDay = (s - 1) * 10;
            uint256 remainingDays = durationDays - stageStartDay;
            
            // 计算本阶段的本金基数
            principalBase = b.principalU + cumulativeReinvest;
            if (principalBase > cumulativeReleased) {
                principalBase = principalBase - cumulativeReleased;
            } else {
                principalBase = 0;
            }
            
            // 计算本阶段的日释本金和完整阶段释放量
            uint256 dailyRelease = remainingDays > 0 ? principalBase / remainingDays : 0;
            uint256 fullStageReleased = dailyRelease * 10;
            cumulativeReleased += fullStageReleased;
            
            // 如果是目标阶段，返回复投金额
            if (s == stage) {
                uint256 stageInterest = principalBase.mulDiv(b.dailyRateWad, WAD) * 10;
                return stageInterest / 2;
            }
            
            // 累计之前阶段的复投
            if (s < stage && stageDecisions[bondId][s] == 1) {
                uint256 stageInterest = principalBase.mulDiv(b.dailyRateWad, WAD) * 10;
                cumulativeReinvest += stageInterest / 2;
            }
        }
        
        return 0;
    }

    function _releasedInterestU(uint256 bondId) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        uint256 durationDays = _durationDays(b.packageId);
        if (b.packageId == 0) {
            uint256 e = BondRelease.elapsedDays(b.startTime, block.timestamp, _daySeconds());
            if (e > durationDays) e = durationDays;
            return b.principalU.mulDiv(b.dailyRateWad, WAD) * e;
        }
        return _releasedInterestByDocFormula(bondId, b, durationDays);
    }

    /**
     * @dev 按文档公式计算利息释放
     * @dev 文档公式：
     *   阶段1：利息 = 初始本金 × 日利率 × 10天
     *   阶段2：利息 = 本金基数2 × 日利率 × 10天（本金基数2 = 初始本金 - 阶段1释放 + 复投1）
     *   阶段3：利息 = 本金基数3 × 日利率 × 10天（本金基数3 = 本金基数2 - 阶段2释放 + 复投2）
     *   没复投的阶段：该阶段利息为0
     */
    function _releasedInterestByDocFormula(uint256 bondId, Bond memory b, uint256 durationDays)
        internal
        view
        returns (uint256 interestU)
    {
        uint256 e = _elapsedDaysCapped(b.startTime, durationDays);
        if (e == 0) return 0;

        uint256 stageCount = durationDays / 10;
        
        // 先计算每个阶段的本金基数和复投金额
        uint256[] memory stagePrincipalBase = new uint256[](stageCount);
        uint256[] memory stageReinvestAmount = new uint256[](stageCount);
        
        uint256 cumulativeReleased = 0;
        uint256 cumulativeReinvest = 0;
        
        for (uint256 stage = 1; stage <= stageCount; stage++) {
            uint256 stageStartDay = (stage - 1) * 10;
            uint256 remainingDays = durationDays - stageStartDay;
            
            // 计算本阶段的本金基数
            uint256 principalBase = b.principalU + cumulativeReinvest;
            if (principalBase > cumulativeReleased) {
                principalBase = principalBase - cumulativeReleased;
            } else {
                principalBase = 0;
            }
            stagePrincipalBase[stage - 1] = principalBase;
            
            // 计算本阶段的日释本金和完整阶段释放量
            uint256 dailyRelease = remainingDays > 0 ? principalBase / remainingDays : 0;
            uint256 fullStageReleased = dailyRelease * 10;
            cumulativeReleased += fullStageReleased;
            
            // 计算本阶段的复投金额（如果有复投）
            if (stage < stageCount && stageDecisions[bondId][stage] == 1) {
                uint256 stageInterestForReinvest = principalBase.mulDiv(b.dailyRateWad, WAD) * 10;
                stageReinvestAmount[stage - 1] = stageInterestForReinvest / 2;
                cumulativeReinvest += stageReinvestAmount[stage - 1];
            }
        }
        
        // 然后计算每个阶段的利息
        for (uint256 stage = 1; stage <= stageCount; stage++) {
            uint256 stageStartDay = (stage - 1) * 10;
            uint256 stageEndDay = stage * 10;
            uint256 remainingDays = durationDays - stageStartDay;
            
            // 如果还没到这个阶段，退出
            if (e <= stageStartDay) break;
            
            uint256 principalBase = stagePrincipalBase[stage - 1];
            uint256 dailyRelease = remainingDays > 0 ? principalBase / remainingDays : 0;
            
            // 计算本阶段的利息
            uint256 stageInterest = 0;
            
            if (stage == 1) {
                // 阶段1：始终有利息
                stageInterest = principalBase.mulDiv(b.dailyRateWad, WAD) * 10;
            } else {
                // 后续阶段：只有上一阶段复投了才有利息
                if (stageDecisions[bondId][stage - 1] == 1) {
                    // 检查是否有延迟复投惩罚
                    uint256 delayDays = _delayDaysForStage(bondId, b.startTime, stage);
                    if (delayDays < 10) {
                        uint256 interestDays = 10 - delayDays;
                        // 延迟期间释放的本金
                        uint256 releasedDuringDelay = dailyRelease * delayDays;
                        uint256 principalForInterest = principalBase > releasedDuringDelay ? principalBase - releasedDuringDelay : 0;
                        stageInterest = principalForInterest.mulDiv(b.dailyRateWad, WAD) * interestDays;
                    }
                }
            }
            
            // 计算本阶段实际经过的天数
            if (e >= stageEndDay) {
                // 完整阶段
                interestU += stageInterest;
            } else {
                // 部分阶段：按比例计算
                uint256 daysInStage = e - stageStartDay;
                if (stageInterest > 0) {
                    interestU += stageInterest * daysInStage / 10;
                }
            }
        }
    }

    function getClaimable(uint256 bondId) external view returns (uint256 principalU, uint256 interestU) {
        Bond memory b = bonds[bondId];
        if (b.owner == address(0)) revert NoBond();
        uint256 rp = _releasedPrincipalU(bondId);
        uint256 ri = _releasedInterestU(bondId);
        principalU = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
        interestU = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
    }

    // =========================
    // 提现
    // =========================
    function claimPrincipal(uint256 bondId) external {
        Bond storage b = bonds[bondId];
        if (b.owner != msg.sender) revert NotOwner();
        uint256 rp = _releasedPrincipalU(bondId);
        uint256 claimableU = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
        if (claimableU == 0) revert NoClaim();

        b.claimedPrincipalU += claimableU;
        _maybeDecreaseActiveCount(bondId);

        uint256 ephAmount = oracle.getEPHAmountForU(claimableU);
        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        // Step2：从 InteractionContract 兑付到 UserWallet
        IInteractionPayout(interactionContract).transferEPH(wallet, ephAmount);
        
        // ✅ A方案：领取本金也顺带推进"昨天"的懒结算（失败不影响领取）（临时禁用）
        // _triggerAutoRun();

        emit ClaimedPrincipal(bondId, msg.sender, claimableU, ephAmount);
    }

    function claimInterest(uint256 bondId) external {
        Bond storage b = bonds[bondId];
        if (b.owner != msg.sender) revert NotOwner();
        uint256 ri = _releasedInterestU(bondId);
        uint256 claimableU = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
        if (claimableU == 0) revert NoClaim();

        b.claimedInterestU += claimableU;

        uint256 ephAmount = oracle.getEPHAmountForU(claimableU);
        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        IInteractionPayout(interactionContract).transferEPH(wallet, ephAmount);

        // ✅ A方案：领取利息也顺带推进"昨天"的懒结算（失败不影响领取）（临时禁用）
        // _triggerAutoRun();

        emit ClaimedInterest(bondId, msg.sender, claimableU, ephAmount);
    }

    /// @notice 一键领取：把该用户“所有订单”当前可领取的本金一次性兑付到 UserWallet
    /// @dev 只需要 1 次钱包确认；内部会逐单更新 claimedPrincipalU，并在必要时扣减 activeBondCount
    function claimAllPrincipal() external returns (uint256 totalClaimU, uint256 totalEphAmount) {
        uint256[] memory ids = userBonds[msg.sender];
        if (ids.length == 0) revert EmptyList();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond storage b = bonds[bondId];
            if (b.owner != msg.sender) continue;

            uint256 rp = _releasedPrincipalU(bondId);
            uint256 claimableU = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
            if (claimableU == 0) continue;

            b.claimedPrincipalU += claimableU;
            totalClaimU += claimableU;
            _maybeDecreaseActiveCount(bondId);
        }

        if (totalClaimU == 0) revert NoClaim();

        totalEphAmount = oracle.getEPHAmountForU(totalClaimU);
        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        IInteractionPayout(interactionContract).transferEPH(wallet, totalEphAmount);

        // ✅ A方案：静态领取也顺带推进"昨天"的懒结算（失败不影响领取）（临时禁用）
        // _triggerAutoRun();
    }

    /// @notice 一键领取：把该用户"所有订单"当前可领取的利息一次性兑付到 UserWallet
    /// @dev 只需要 1 次钱包确认；内部会逐单更新 claimedInterestU
    function claimAllInterest() external returns (uint256 totalClaimU, uint256 totalEphAmount) {
        uint256[] memory ids = userBonds[msg.sender];
        if (ids.length == 0) revert EmptyList();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond storage b = bonds[bondId];
            if (b.owner != msg.sender) continue;

            uint256 ri = _releasedInterestU(bondId);
            uint256 claimableU = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
            if (claimableU == 0) continue;

            b.claimedInterestU += claimableU;
            totalClaimU += claimableU;
        }

        if (totalClaimU == 0) revert NoClaim();

        totalEphAmount = oracle.getEPHAmountForU(totalClaimU);
        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        IInteractionPayout(interactionContract).transferEPH(wallet, totalEphAmount);

        // ✅ A方案：静态领取也顺带推进"昨天"的懒结算（失败不影响领取）（临时禁用）
        // _triggerAutoRun();
    }

    /// @notice ✅ 把"当前可领取利息(U)"转入 UserWallet.internalInterestU（不兑付 EPH）
    /// @dev 用于“用未领取余额支付/复投”：先把可领利息转成 internalInterestU，再用 useInternal=true 下单/复投
    ///      注意：这会增加 claimedInterestU，因此之后 getClaimable 的 interestU 会减少（因为已经被转入 internal）
    function reserveAllInterestToInternal() external returns (uint256 totalReservedU) {
        uint256[] memory ids = userBonds[msg.sender];
        if (ids.length == 0) revert EmptyList();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond storage b = bonds[bondId];
            if (b.owner != msg.sender) continue;

            uint256 ri = _releasedInterestU(bondId);
            uint256 claimableU = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
            if (claimableU == 0) continue;

            b.claimedInterestU += claimableU;
            totalReservedU += claimableU;
        }

        if (totalReservedU == 0) revert NoClaim();

        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        // 需要 wallet 已授权本合约（UserWallet.setAuthorizedSystemContract）
        IUserWalletBond(wallet).addInternalInterestU(totalReservedU);

        // ✅ A方案：顺带推进"昨天"的懒结算（失败不影响本操作）（临时禁用）
        // _triggerAutoRun();
    }

    /// @notice ✅（按产品图）一键领取：把该用户“所有订单”当前可领取的本金 + 利息一次性兑付到 UserWallet
    /// @dev 单按钮=单次钱包确认：把可领本金U与可领利息U汇总后，统一按 U->EPH 兑付
    function claimAll() external returns (uint256 totalPrincipalU, uint256 totalInterestU, uint256 totalEphAmount) {
        uint256[] memory ids = userBonds[msg.sender];
        if (ids.length == 0) revert EmptyList();

        for (uint256 i = 0; i < ids.length; i++) {
            uint256 bondId = ids[i];
            Bond storage b = bonds[bondId];
            if (b.owner != msg.sender) continue;

            // principal
            uint256 rp = _releasedPrincipalU(bondId);
            uint256 cp = rp > b.claimedPrincipalU ? (rp - b.claimedPrincipalU) : 0;
            if (cp > 0) {
                b.claimedPrincipalU += cp;
                totalPrincipalU += cp;
                _maybeDecreaseActiveCount(bondId);
            }

            // interest
            uint256 ri = _releasedInterestU(bondId);
            uint256 ci = ri > b.claimedInterestU ? (ri - b.claimedInterestU) : 0;
            if (ci > 0) {
                b.claimedInterestU += ci;
                totalInterestU += ci;
            }
        }

        if (totalPrincipalU + totalInterestU == 0) revert NoClaim();

        totalEphAmount = oracle.getEPHAmountForU(totalPrincipalU + totalInterestU);
        address wallet = accountManager.getWallet(msg.sender);
        if (wallet == address(0)) revert NoWallet();
        IInteractionPayout(interactionContract).transferEPH(wallet, totalEphAmount);

        // ✅ A方案：静态领取也顺带推进"昨天"的懒结算（失败不影响领取）（临时禁用）
        // _triggerAutoRun();
    }

    function _maybeDecreaseActiveCount(uint256 bondId) internal {
        Bond memory b = bonds[bondId];
        uint256 durationDays = _durationDays(b.packageId);
        bool matured = BondRelease.elapsedDays(b.startTime, block.timestamp, _daySeconds()) >= durationDays;
        bool principalFullyClaimed = b.claimedPrincipalU >= b.principalU;
        if (matured && principalFullyClaimed && activeBondCount[b.owner] > 0) {
            activeBondCount[b.owner] -= 1;

            // ===== B2 hooks：订单结束后，扣减 activeTotalU，并向上级链路扣减 teamPerformanceU =====
            if (!_activeRemoved[bondId]) {
                _activeRemoved[bondId] = true;
                uint256 totalActive = b.principalU + bondExtraActiveU[bondId];
                uint256 beforeU = activeTotalU[b.owner];
                activeTotalU[b.owner] = beforeU > totalActive ? (beforeU - totalActive) : 0;
                // _b2UpdateTeamPerformance(b.owner, -int256(totalActive));
                
                // ✅ 等级降级：订单到期后根据剩余未到期订单本金判断是否降级
                // 如果有节点则不会降到 V0
                accountManager.updateLevelOnExpiry(b.owner, activeTotalU[b.owner]);
            }
        }
    }

    function _recordBombOrder(address user, uint256 amountU) internal {
        address bp = bombPool;
        if (bp == address(0)) return;
        // ✅ 不要因为爆破池记录失败而影响下单/复投主流程
        IBombPoolOrderRecorder(bp).recordOrder(user, amountU);
    }

    // =========================
    // 复投/不复投（MVP：只记录阶段决策，释放公式会读取）
    // =========================
    /// @notice 前端/脚本用于判断"当前是否可复投 & 可复投金额"
    /// @dev 只能复投当前阶段，不允许补复投之前错过的阶段
    /// @dev ✅ 即使本阶段没利息（因为之前没复投），也可以用之前累积的利息余额来复投
    function canReinvest(uint256 bondId) public view returns (bool ok, uint256 reinvestU, uint256 stage) {
        Bond memory b = bonds[bondId];
        if (b.owner == address(0)) revert NoBond();
        uint256 durationDays = _durationDays(b.packageId);
        if (b.packageId == 0) return (false, 0, 0);

        uint256 e = _elapsedDaysCapped(b.startTime, durationDays);
        if (e < 10) return (false, 0, 0); // 第1阶段结束后才可能复投
        if (e >= durationDays) return (false, 0, 0);

        uint256 currentStage = e / 10; // Day10~19 => stage=1；Day20~29 => stage=2 ...
        uint256 lastStage = durationDays / 10;
        if (currentStage >= lastStage) return (false, 0, currentStage); // 最后一轮不复投

        // ✅ 只能复投当前阶段，不允许补复投
        stage = currentStage;
        
        // 检查当前阶段是否已经复投过了
        if (stageDecisions[bondId][stage] == 1) {
            // 当前阶段已复投，需要等到下一个阶段才能再复投
            return (false, 0, stage);
        }
        
        // ✅ 计算复投金额
        // 1. 如果本阶段有利息（之前阶段都复投了），复投金额 = 本阶段利息 × 50%
        // 2. 如果本阶段没利息（之前阶段没复投），用【上一个有利息的阶段的利息】× 50%
        uint256 stageInterest = _getStageInterestForReinvest(bondId, stage);
        
        if (stageInterest > 0) {
            // 本阶段有利息，正常计算复投金额
            reinvestU = stageInterest / 2;
        } else {
            // ✅ 修复：本阶段没利息，用【上一个有利息的阶段的利息】× 50%
            uint256 lastInterestStage = _findLastInterestStage(bondId, stage);
            if (lastInterestStage > 0) {
                uint256 lastStageInterest = _getStageInterestFromSimulation(bondId, lastInterestStage);
                reinvestU = lastStageInterest / 2;
            }
        }
        
        ok = reinvestU > 0;
    }

    /// @notice 计算复投金额（预估）
    /// @dev 复投金额 = 当前阶段的利息 × 50%
    /// @dev 如果本阶段没利息（之前阶段没复投），则用【上一个有利息的阶段的利息】× 50%
    function _reinvestUPreview(uint256 bondId, uint256 stage) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        
        if (stage == 1) {
            // 第1阶段复投：基于初始本金的10天利息
            return b.principalU * b.dailyRateWad / WAD * 10 / 2;
        }
        
        // 后续阶段：计算本阶段利息
        uint256 stageInterest = _getStageInterestForReinvest(bondId, stage);
        
        if (stageInterest > 0) {
            // 本阶段有利息，正常计算
            return stageInterest / 2;
        }
        
        // ✅ 修复：本阶段没利息（之前阶段没复投），用【上一个有利息的阶段的利息】× 50%
        // 找到最后一个有利息的阶段
        uint256 lastInterestStage = _findLastInterestStage(bondId, stage);
        if (lastInterestStage > 0) {
            uint256 lastStageInterest = _getStageInterestFromSimulation(bondId, lastInterestStage);
            return lastStageInterest / 2;
        }
        
        return 0;
    }
    
    /// @notice 找到最后一个有利息的阶段
    /// @dev 从当前阶段往前找，直到找到一个有利息的阶段
    function _findLastInterestStage(uint256 bondId, uint256 currentStage) internal view returns (uint256) {
        // 获取所有阶段的利息
        (uint256[] memory stageInterestTotal, ) = _simulateSchedule(bondId);
        
        // 从当前阶段往前找
        for (uint256 s = currentStage; s >= 1; s--) {
            if (s <= stageInterestTotal.length && stageInterestTotal[s - 1] > 0) {
                return s;
            }
            if (s == 1) break; // 防止下溢
        }
        return 0;
    }
    
    /// @notice 从模拟结果中获取某阶段的利息
    function _getStageInterestFromSimulation(uint256 bondId, uint256 stage) internal view returns (uint256) {
        (uint256[] memory stageInterestTotal, ) = _simulateSchedule(bondId);
        if (stage > 0 && stage <= stageInterestTotal.length) {
            return stageInterestTotal[stage - 1];
        }
        return 0;
    }

    /// @notice 获取某阶段的预估利息（用于复投金额计算）
    /// @dev 返回完整阶段的利息，使用该阶段开始时的本金基数
    function _getStageInterestForReinvest(uint256 bondId, uint256 stage) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        
        if (stage == 1) {
            // 第1阶段：完整10天利息，基于初始本金
            return b.principalU * b.dailyRateWad / WAD * 10;
        }
        
        // 后续阶段：检查上一阶段是否复投了
        if (stageDecisions[bondId][stage - 1] != 1) {
            // 上一阶段没复投，本阶段没有利息基础
            return 0;
        }
        
        // ✅ 修复：使用 _simulateSchedule 获取该阶段的正确利息
        // _simulateSchedule 会考虑之前的释放和复投，计算出每个阶段的正确利息
        (uint256[] memory stageInterestTotal, ) = _simulateSchedule(bondId);
        
        if (stage <= stageInterestTotal.length) {
            return stageInterestTotal[stage - 1]; // stage 是 1-based，数组是 0-based
        }
        
        return 0;
    }

    /// @notice 获取某阶段的实际利息（已复投的阶段）
    /// @dev 根据复投时间计算实际有利息的天数
    function _getActualStageInterest(uint256 bondId, uint256 stage) internal view returns (uint256) {
        Bond memory b = bonds[bondId];
        uint256 durationDays = _durationDays(b.packageId);
        
        // 获取复投时的天数
        uint256 reinvestDayNum = reinvestDay[bondId][stage];
        if (reinvestDayNum == 0) {
            // 没有记录复投日（可能是旧数据），返回完整利息
            return b.principalU * b.dailyRateWad / WAD * 10;
        }
        
        // 计算该阶段的利息天数
        uint256 stageEndDay = (stage + 1) * 10; // stage=1 对应 day 1-10，stage=2 对应 day 11-20
        if (stageEndDay > durationDays) stageEndDay = durationDays;
        
        // 利息天数 = 本阶段结束日 - 复投日
        // 复投是在阶段 stage 结束后进行的，影响的是 stage+1 阶段的利息
        // 但这里我们计算的是 stage 阶段本身的利息（作为复投金额的基础）
        
        // 实际上，reinvestDay 记录的是"复投时经过的天数"
        // 如果用户在 day 15 复投了 stage=1，那么 reinvestDay[1] = 15
        // stage=2 的利息从 day 15 开始到 day 20，共 5 天
        
        // 这里计算的是 stage 阶段的利息，用于下一阶段复投金额计算
        // 所以需要计算 stage+1 阶段从复投日开始的利息天数
        uint256 nextStageEndDay = (stage + 1) * 10;
        if (nextStageEndDay > durationDays) nextStageEndDay = durationDays;
        
        uint256 interestDays = 0;
        if (reinvestDayNum < nextStageEndDay) {
            interestDays = nextStageEndDay - reinvestDayNum;
            if (interestDays > 10) interestDays = 10;
        }
        
        if (interestDays == 0) return 0;
        
        return b.principalU * b.dailyRateWad / WAD * interestDays;
    }

    function reinvest(uint256 bondId, bool useInternal) external {
        Bond memory b = bonds[bondId];
        if (b.owner != msg.sender) revert NotOwner();
        if (b.packageId == 0) revert BadPackage();

        (bool ok, uint256 reinvestU, uint256 stage) = canReinvest(bondId);
        if (!ok) revert CannotReinvest();
        if (reinvestU == 0) revert ZeroAmount();

        // 扣款：
        // - useInternal=true：✅ 优先从可领取利息扣，不够再从可领取本金扣
        // - useInternal=false：扣 EPH
        if (useInternal) {
            _deductFromClaimable(bondId, reinvestU);
        } else {
            uint256 ephAmount = oracle.getEPHAmountForU(reinvestU);
            // ✅ 按需求：复投 EPH 90% 留交互合约（兑付池），10% 打到国库（owner 可调 bps）
            address ic = interactionContract;
            if (ic == address(0)) revert ICNotSet();
            IInteractionSplitView v = IInteractionSplitView(ic);
            address t = v.treasury();
            if (t == address(0)) revert ZeroAddress();

            uint256 poolBps = v.bondPoolBps();
            uint256 poolPart = Math.mulDiv(ephAmount, poolBps, 10_000);
            uint256 trePart = ephAmount - poolPart;

            if (poolPart > 0) EPH.safeTransferFrom(msg.sender, ic, poolPart);
            if (trePart > 0) EPH.safeTransferFrom(msg.sender, t, trePart);
        }

        stageDecisions[bondId][stage] = 1;
        stageReinvestTime[bondId][stage] = block.timestamp;
        
        // 记录复投时的天数（用于计算该阶段从复投那天开始的利息）
        Bond memory bForDay = bonds[bondId];
        uint256 durationDays = _durationDays(bForDay.packageId);
        uint256 elapsedDays = _elapsedDaysCapped(bForDay.startTime, durationDays);
        reinvestDay[bondId][stage] = elapsedDays;

        // Step1：把"复投金额（U）"计入 InteractionContract.dailyReinvestU
        _recordDailyReinvestU(reinvestU);

        emit Reinvested(bondId, stage, reinvestU, useInternal);

        // ===== B2 hooks =====
        bondExtraActiveU[bondId] += reinvestU;
        _applyReinvestAccounting(msg.sender, reinvestU);
        // ✅ 修复：复投不计入爆破池（只有下单才计入）
        // _recordBombOrder(msg.sender, reinvestU);

        // ✅ A方案：复投也顺带推进"昨天"的懒结算（失败不影响复投）（临时禁用）
        // _triggerAutoRun();
    }

    /**
     * @notice ✅ 批量复投（同一用户、同一套餐）：一次交易处理多笔订单
     *
     * 为什么能提升体验？
     * - 用户只需要签名/确认 **1 笔复投交易**
     * - 仍可能需要 **1 次 approve**（ERC20 机制限制）：建议用户给 BondCore 一个较大的 allowance（例如 MaxUint256），后续就不再弹 approve
     *
     * 入参建议（前端做法）：
     * - 先用 getActiveBonds(user) 拿到所有 bondId
     * - 过滤出 packageId=1(30天) 或 2(60天) 的 bondId 数组
     * - 调用本函数 batchReinvestByPackage(packageId, bondIds, useInternal)
     *
     * 行为：
     * - 只处理：属于 msg.sender 且 packageId 匹配 且 canReinvest==true 的订单
     * - 其他订单会被“跳过”，不会导致整笔 revert
     */
    function batchReinvestByPackage(uint8 packageId, uint256[] calldata bondIds, bool useInternal)
        external
        returns (uint256 processed, uint256 totalReinvestU, uint256 totalEphAmount)
    {
        // 仅允许 30/60 套餐批量复投
        if (packageId != 1 && packageId != 2) revert BadPackage();
        uint256 n = bondIds.length;
        if (n == 0) revert EmptyList();
        // 防止极端输入导致 gas 爆炸（业务上 maxActiveBonds 默认 5，这里留一点余量）
        if (n > 20) revert TooManyBonds();

        for (uint256 i = 0; i < n; i++) {
            (uint256 reinvestU, uint256 ephAmount) = _batchTryReinvestOne(bondIds[i], packageId, useInternal);
            if (reinvestU == 0) continue;
            processed += 1;
            totalReinvestU += reinvestU;
            totalEphAmount += ephAmount;
        }

        if (processed == 0) revert CannotReinvest();
        if (totalReinvestU == 0) revert ZeroAmount();

        // ✅ useInternal=true：每个债券独立扣款（优先从利息扣，不够再从本金扣）
        // 注意：扣款已经在 _batchTryReinvestOne 中处理了
        // 这里不需要额外操作

        // Step1：按总额一次性记账到当日（InteractionContract 内部是 +=，聚合安全）
        _recordDailyReinvestU(totalReinvestU);
        // B2：按总额一次性上报（减少 gas）
        _applyReinvestAccounting(msg.sender, totalReinvestU);
        // _triggerAutoRun();

        emit BatchReinvested(msg.sender, packageId, n, processed, totalReinvestU, totalEphAmount, useInternal);
    }

    /// @dev 批量复投的“单笔处理”封装（让外层函数变量更少，避免 stack too deep）
    function _batchTryReinvestOne(uint256 bondId, uint8 packageId, bool useInternal)
        internal
        returns (uint256 reinvestU, uint256 ephAmount)
    {
        Bond memory b = bonds[bondId];
        if (b.owner != msg.sender) return (0, 0);
        if (b.packageId != packageId) return (0, 0);
        if (b.packageId == 0) return (0, 0);

        (bool ok, uint256 u, uint256 stage) = canReinvest(bondId);
        if (!ok || u == 0) return (0, 0);

        // 1) 扣款
        if (useInternal) {
            // ✅ 优先从利息扣，不够再从本金扣
            _deductFromClaimable(bondId, u);
        } else {
            // 扣 EPH
            address ic = interactionContract;
            if (ic == address(0)) revert ICNotSet();
            IInteractionSplitView v = IInteractionSplitView(ic);
            address treasury = v.treasury();
            if (treasury == address(0)) revert ZeroAddress();
            uint256 poolBps = v.bondPoolBps();

            uint256 eph = oracle.getEPHAmountForU(u);
            if (eph == 0) return (0, 0);
            uint256 poolPart = Math.mulDiv(eph, poolBps, 10_000);
            uint256 trePart = eph - poolPart;
            if (poolPart > 0) EPH.safeTransferFrom(msg.sender, ic, poolPart);
            if (trePart > 0) EPH.safeTransferFrom(msg.sender, treasury, trePart);
            ephAmount = eph;
        }

        // 2) 写状态
        stageDecisions[bondId][stage] = 1;
        stageReinvestTime[bondId][stage] = block.timestamp;
        
        // 记录复投时的天数（用于计算该阶段从复投那天开始的利息）
        uint256 durationDays = _durationDays(b.packageId);
        uint256 elapsedDays = _elapsedDaysCapped(b.startTime, durationDays);
        reinvestDay[bondId][stage] = elapsedDays;
        
        bondExtraActiveU[bondId] += u;
        emit Reinvested(bondId, stage, u, useInternal);

        // ✅ 修复：复投不计入爆破池（只有下单才计入）
        // _recordBombOrder(msg.sender, u);

        reinvestU = u;
    }

    /// @dev 把“复投金额（U）”计入 activeTotalU，并向奖励控制器上报（B2）
    function _applyReinvestAccounting(address user, uint256 reinvestU) internal {
        if (reinvestU == 0) return;
        activeTotalU[user] += reinvestU;
        // _b2RecordActivity(user, reinvestU);
        // _b2UpdateTeamPerformance(user, int256(reinvestU));
    }

    function _recordDailyReinvestU(uint256 amountU) internal {
        address ic = interactionContract;
        if (ic == address(0)) revert ICNotSet();
        // ✅ 产品需求：动态奖励按复投全额计算，不乘比例
        uint256 day = block.timestamp / _daySeconds();
        IInteractionRecorder(ic).recordDailyReinvestU(day, amountU);
    }

    function skipReinvest(uint256 bondId) external {
        Bond memory b = bonds[bondId];
        if (b.owner != msg.sender) revert NotOwner();
        if (b.packageId == 0) revert BadPackage();

        (bool ok, , uint256 stage) = this.canReinvest(bondId);
        if (!ok) revert CannotSkip();

        stageDecisions[bondId][stage] = 2;
        // _triggerAutoRun();  // 临时禁用
        emit SkippedReinvest(bondId, stage);
    }

    /// @dev ✅ 优化后的 autoRun：只处理前一天，使用足够的 gas
    function _triggerAutoRun() public {
        address ic = interactionContract;
        if (ic == address(0)) return;
        
        // 获取当前 day，只处理 day-1（T+1 规则）
        uint256 dayNow = IAutoRunLike(ic).currentDay();
        if (dayNow > 0) {
            // Give more gas for settlement operations (5M should be sufficient)
            IAutoRunLike(ic).autoRunForDay{gas: 5000000}(dayNow - 1, 30);
        }
    }
}


