// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";

/// @notice TimeConfig 接口，用于获取测试网/主网的时间配置
interface ITimeConfigForPackages {
    function daySeconds() external view returns (uint256);
}

/**
 * @title BondPackages
 * @notice 债券套餐配置（MVP）
 *
 * 术语解释（给初学者）：
 * - **套餐(package)**：一组“周期 + 日利率”等规则的集合。用户下单时选择其中一个套餐。
 * - **日利率(dailyRate)**：每天产生利息的比例。用 WAD（1e18）表示：
 *   例如 0.6% = 0.006 = 6e15。
 *
 * 注意：文档里有“每60天利率增长”的复杂规则。为了先跑通闭环，
 * MVP 只实现：3个固定套餐 + 可由 owner 手动更新利率。
 */
contract BondPackages is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    struct Package {
        uint8 durationDays;      // 周期（10/30/60）
        uint256 dailyRateWad;    // 日利率（WAD）
        bool isCompound;         // 是否复利（MVP：由 BondCore 用阶段复投逻辑实现）
        uint256 minAmountU;      // 最低入金（U，1e18）
    }

    Package[3] public packages;

    event PackageUpdated(uint8 indexed packageId, uint8 durationDays, uint256 dailyRateWad, bool isCompound, uint256 minAmountU);
    event LaunchTimeStarted(uint256 launchTime, address indexed starter);
    event BondCoreSet(address indexed bondCore);
    event TimeConfigSet(address indexed oldAddr, address indexed newAddr);

    // ========= 利率增长规则（全网统一）=========
    // - 10天套餐不增长
    // - 从“全网第一次入金（第一次 createBond）”开始计时
    // - 每 60 天增长一次，最多增长 2 次（约 4 个月到顶）
    // - 30天：1.2% -> 1.3% -> 1.4%
    // - 60天：1.4% -> 1.5% -> 1.6%
    // - 只对"新下单"生效（BondCore 下单时会把 dailyRateWad 锁进订单）
    uint256 public constant GROWTH_DAYS = 60; // 每 60 "系统天" 增长一次
    uint256 public constant GROWTH_STEP_WAD = 1e15; // 0.1% = 0.001 = 1e15
    uint256 public constant MAX_STEPS = 2;

    uint256 public launchTime; // 0 表示尚未开始（未发生首笔入金）
    address public bondCore;   // 仅允许 BondCore 触发"首笔入金开始计时"
    
    /// @notice 时间配置合约（测试网加速时间用）
    address public timeConfig;

    modifier onlyBondCore() {
        require(msg.sender == bondCore, "BP: not bondCore");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_) external initializer {
        require(owner_ != address(0), "BP: zero owner");
        __Ownable_init(owner_);
        // 对齐文档默认值（MVP：固定）
        // 0: 10天，0.6% 单利，最低 300U
        packages[0] = Package({durationDays: 10, dailyRateWad: 6e15, isCompound: false, minAmountU: 300e18});
        // 1: 30天，1.2% 复利（阶段复投），最低 300U
        packages[1] = Package({durationDays: 30, dailyRateWad: 12e15, isCompound: true, minAmountU: 300e18});
        // 2: 60天，1.4% 复利（阶段复投），最低 300U
        packages[2] = Package({durationDays: 60, dailyRateWad: 14e15, isCompound: true, minAmountU: 300e18});
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// @notice 绑定 BondCore（仅需设置一次）
    function setBondCore(address core) external onlyOwner {
        require(core != address(0), "BP: zero core");
        require(bondCore == address(0), "BP: core already set");
        bondCore = core;
        emit BondCoreSet(core);
    }

    /// @notice 由 BondCore 在"首笔入金"时调用，记录上线时间（只会成功一次）
    function startLaunchIfNeeded() external onlyBondCore {
        if (launchTime != 0) return;
        launchTime = block.timestamp;
        emit LaunchTimeStarted(launchTime, msg.sender);
    }

    /// @notice 设置时间配置合约（用于测试网加速时间）
    function setTimeConfig(address tc) external onlyOwner {
        require(tc != address(0), "BP: zero timeConfig");
        address old = timeConfig;
        timeConfig = tc;
        emit TimeConfigSet(old, tc);
    }

    /// @dev 获取每天的秒数（主网86400，测试网可能更短）
    function _daySeconds() internal view returns (uint256) {
        address tc = timeConfig;
        if (tc == address(0)) return 86400; // 默认主网
        return ITimeConfigForPackages(tc).daySeconds();
    }

    function _currentSteps() internal view returns (uint256) {
        uint256 t0 = launchTime;
        if (t0 == 0) return 0;
        
        // ✅ 修复：使用 TimeConfig 的 daySeconds，而不是硬编码 86400
        uint256 growthPeriod = GROWTH_DAYS * _daySeconds(); // 60 "系统天"
        uint256 steps = (block.timestamp - t0) / growthPeriod;
        if (steps > MAX_STEPS) steps = MAX_STEPS;
        return steps;
    }

    function _applyGrowth(uint8 packageId, uint256 baseRateWad) internal view returns (uint256) {
        // 10天套餐不增长
        if (packageId == 0) return baseRateWad;

        uint256 steps = _currentSteps();
        if (steps == 0) return baseRateWad;

        // 30天：封顶 1.4%
        if (packageId == 1) {
            uint256 r = baseRateWad + steps * GROWTH_STEP_WAD;
            uint256 maxR = 14e15;
            return r > maxR ? maxR : r;
        }

        // 60天：封顶 1.6%
        if (packageId == 2) {
            uint256 r = baseRateWad + steps * GROWTH_STEP_WAD;
            uint256 maxR = 16e15;
            return r > maxR ? maxR : r;
        }

        return baseRateWad;
    }

    function setPackage(
        uint8 packageId,
        uint8 durationDays,
        uint256 dailyRateWad,
        bool isCompound,
        uint256 minAmountU
    ) external onlyOwner {
        require(packageId < 3, "BP: bad id");
        require(durationDays > 0, "BP: bad duration");
        require(dailyRateWad > 0, "BP: bad rate");
        packages[packageId] = Package({
            durationDays: durationDays,
            dailyRateWad: dailyRateWad,
            isCompound: isCompound,
            minAmountU: minAmountU
        });
        emit PackageUpdated(packageId, durationDays, dailyRateWad, isCompound, minAmountU);
    }

    function getPackage(uint8 packageId) external view returns (Package memory) {
        require(packageId < 3, "BP: bad id");
        Package memory p = packages[packageId];
        p.dailyRateWad = _applyGrowth(packageId, p.dailyRateWad);
        return p;
    }
}


