// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";

/**
 * @title TimeConfig
 * @notice 全局时间配置合约，用于测试网加速时间
 *
 * 功能说明：
 * - 主网：daySeconds = 86400（正常1天）
 * - 测试网：daySeconds = 10（1天=10秒，方便快速测试）
 *
 * 其他合约通过 ITimeConfig(timeConfig).daySeconds() 获取一天的秒数，
 * 然后用 block.timestamp / daySeconds 计算当前"逻辑天数"。
 *
 * 设计原则：
 * - 可升级（UUPS）
 * - 只有 owner 可以修改配置
 * - 提供便捷的 getCurrentDay() 和 getElapsedDays() 函数
 */
contract TimeConfig is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    /// @notice 一天的秒数（主网 86400，测试网可设为 10）
    uint256 public daySeconds;
    
    /// @notice 是否是测试网模式
    bool public isTestnet;

    event DaySecondsUpdated(uint256 oldValue, uint256 newValue);
    event TestnetModeSet(bool enabled);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @param owner_ 合约 owner
     * @param _isTestnet 是否是测试网（true = 10秒/天，false = 86400秒/天）
     */
    function initialize(address owner_, bool _isTestnet) external initializer {
        __Ownable_init(owner_);
        
        isTestnet = _isTestnet;
        daySeconds = _isTestnet ? 10 : 86400;
        
        emit TestnetModeSet(_isTestnet);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    // ========== Owner Functions ==========

    /**
     * @notice 设置一天的秒数
     * @dev 只有 owner 可以调用。用于灵活调整测试速度。
     */
    function setDaySeconds(uint256 _daySeconds) external onlyOwner {
        require(_daySeconds > 0, "TC: zero daySeconds");
        require(_daySeconds <= 86400, "TC: too large"); // 最多正常1天
        uint256 old = daySeconds;
        daySeconds = _daySeconds;
        emit DaySecondsUpdated(old, _daySeconds);
    }

    /**
     * @notice 切换测试网模式
     * @dev true = 10秒/天，false = 86400秒/天
     */
    function setTestnetMode(bool _isTestnet) external onlyOwner {
        isTestnet = _isTestnet;
        daySeconds = _isTestnet ? 10 : 86400;
        emit TestnetModeSet(_isTestnet);
    }

    // ========== View Functions ==========

    /**
     * @notice 获取当前"逻辑天数"
     * @return 从 Unix epoch 开始的逻辑天数
     */
    function getCurrentDay() external view returns (uint256) {
        return block.timestamp / daySeconds;
    }

    /**
     * @notice 计算从 startTime 到现在经过的"逻辑天数"
     */
    function getElapsedDays(uint256 startTime) external view returns (uint256) {
        if (block.timestamp <= startTime) return 0;
        return (block.timestamp - startTime) / daySeconds;
    }

    /**
     * @notice 获取某个"逻辑天"的开始时间戳
     */
    function getDayStart(uint256 day) external view returns (uint256) {
        return day * daySeconds;
    }

    /**
     * @notice 检查是否已经过了某个"逻辑天"的结束时间（T+1 检查）
     */
    function isPastDay(uint256 day) external view returns (bool) {
        return block.timestamp >= (day + 1) * daySeconds;
    }
}

/**
 * @title ITimeConfig
 * @notice TimeConfig 的接口，供其他合约使用
 */
interface ITimeConfig {
    function daySeconds() external view returns (uint256);
    function isTestnet() external view returns (bool);
    function getCurrentDay() external view returns (uint256);
    function getElapsedDays(uint256 startTime) external view returns (uint256);
    function getDayStart(uint256 day) external view returns (uint256);
    function isPastDay(uint256 day) external view returns (bool);
}

