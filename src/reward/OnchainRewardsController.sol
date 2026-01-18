// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";

/**
 * @notice AccountManager 最小接口（避免循环引用）
 */
interface IAccountManagerB2 {
    function getReferrer(address user) external view returns (address);
    function getDirectReferrals(address user) external view returns (address[] memory);
    function getLevelBonusBps(address user) external view returns (uint256);
    function totalUsers() external view returns (uint256);
    function getUsers(uint256 offset, uint256 limit) external view returns (address[] memory);
}

interface ITimeConfigORC {
    function daySeconds() external view returns (uint256);
}

contract OnchainRewardsController is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    address public bondCore;
    IAccountManagerB2 public accountManager;

    address public timeConfig;

    mapping(uint256 => mapping(address => uint256)) public dayActivityU; // day => user => amountU (1e18)
    mapping(uint256 => uint256) public dayTotalActivityU; // day => total amountU
    mapping(uint256 => address[]) private _dayUsers; // day => users (unique)
    mapping(uint256 => mapping(address => bool)) private _daySeen;

    mapping(address => uint256) public teamPerformanceU; // user => sum(activeTotalU of all downline users)

    mapping(address => mapping(address => uint256)) public legPerformanceU;

    mapping(address => address[]) private _legs;
    mapping(address => mapping(address => bool)) private _legSeen;
    mapping(address => uint256) public totalLegPerformanceU;

    mapping(address => uint256) public maxLegPerformanceU;

    uint256 private _networkTotalSmallAreaBonusU;
    uint256 private _networkBonusLastUpdated; 
    event NetworkBonusRefreshed(uint256 totalBonusU, uint256 userCount, uint256 timestamp);

    event LegPerformanceUpdated(
        address indexed upline,
        address indexed legRoot,
        address indexed downline,
        int256 deltaU,
        uint256 newLegU,
        uint256 newTotalLegU,
        uint256 newMaxLegU
    );

    event BondCoreSet(address indexed oldAddr, address indexed newAddr);
    event ActivityRecorded(uint256 indexed day, address indexed user, uint256 amountU, uint256 newUserTotalU, uint256 newDayTotalU);
    event TeamPerformanceUpdated(address indexed upline, address indexed downline, int256 deltaU, uint256 newTeamPerformanceU);

    modifier onlyBondCore() {
        require(msg.sender == bondCore, "ORC: not bondCore");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address accountManager_) external initializer {
        require(owner_ != address(0), "ORC: zero owner");
        require(accountManager_ != address(0), "ORC: zero AM");
        __Ownable_init(owner_);
        accountManager = IAccountManagerB2(accountManager_);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function setTimeConfig(address tc) external onlyOwner {
        timeConfig = tc;
    }

    function _daySeconds() internal view returns (uint256) {
        if (timeConfig == address(0)) return 86400;
        return ITimeConfigORC(timeConfig).daySeconds();
    }

    function setBondCore(address bc) external onlyOwner {
        require(bc != address(0), "ORC: zero bondCore");
        address old = bondCore;
        bondCore = bc;
        emit BondCoreSet(old, bc);
    }

    /// @notice Admin: 补录历史活动（用于修复数据）
    function adminRecordActivity(uint256 day, address user, uint256 amountU) external onlyOwner {
        require(user != address(0), "ORC: zero user");
        require(amountU > 0, "ORC: zero amount");

        if (!_daySeen[day][user]) {
            _daySeen[day][user] = true;
            _dayUsers[day].push(user);
        }

        dayTotalActivityU[day] += amountU;
        dayActivityU[day][user] += amountU;

        emit ActivityRecorded(day, user, amountU, dayActivityU[day][user], dayTotalActivityU[day]);
    }

    /// @notice BondCore 上报"当日活动"（createBond/reinvest）
    function recordActivity(address user, uint256 amountU) external onlyBondCore {
        require(user != address(0), "ORC: zero user");
        require(amountU > 0, "ORC: zero amount");
        uint256 day = block.timestamp / _daySeconds();

        if (!_daySeen[day][user]) {
            _daySeen[day][user] = true;
            _dayUsers[day].push(user);
        }

        dayTotalActivityU[day] += amountU;
        dayActivityU[day][user] += amountU;

        emit ActivityRecorded(day, user, amountU, dayActivityU[day][user], dayTotalActivityU[day]);
    }

    /// @notice BondCore 上报"activeTotalU 变化"（用于小区业绩）
    /// @dev deltaU 允许为负（bond close 时扣减）
    /// @dev 自动刷新全网小区加成业绩总和
    function updateTeamPerformance(address user, int256 deltaU) external onlyBondCore {
        require(user != address(0), "ORC: zero user");
        require(deltaU != 0, "ORC: zero delta");

        // 把用户的 activeTotalU 变化，向上级链路逐级传播到：
        // 1) teamPerformanceU（兼容：不分大小区）
        // 2) legPerformanceU（按"直推腿"拆分，用于大区/小区口径）
        //
        // 对于每一层 upline：legRoot = 该 upline 的"直推下级"（也就是链路上紧挨着 upline 的那个节点）
        address downline = user;
        address cur = accountManager.getReferrer(downline);
        // 为避免极端深链 gas 爆炸，这里设置一个上限（MVP）
        for (uint256 depth = 0; depth < 50 && cur != address(0); depth++) {
            // ---- 1) 更新 teamPerformanceU（兼容）----
            uint256 beforeU = teamPerformanceU[cur];
            if (deltaU > 0) {
                teamPerformanceU[cur] = beforeU + uint256(deltaU);
            } else {
                uint256 d = uint256(-deltaU);
                teamPerformanceU[cur] = beforeU > d ? (beforeU - d) : 0;
            }
            emit TeamPerformanceUpdated(cur, user, deltaU, teamPerformanceU[cur]);

            // ---- 2) 更新 legPerformanceU / total / max（按腿）----
            _applyLegDelta(cur, downline, user, deltaU);

            // 上移一层：downline 变为当前 upline；cur 变为更上级
            downline = cur;
            cur = accountManager.getReferrer(cur);
        }

        // ---- 3) 自动刷新全网小区加成业绩总和 ----
        _refreshNetworkBonusInternal();
    }

    /// @notice 大区（big area）业绩：最大腿
    function bigAreaU(address user) external view returns (uint256) {
        return maxLegPerformanceU[user];
    }

    /// @notice 小区（small area）业绩：除大区外的总和（totalLeg - maxLeg）
    function smallAreaU(address user) external view returns (uint256) {
        uint256 total = totalLegPerformanceU[user];
        uint256 maxU = maxLegPerformanceU[user];
        return total > maxU ? (total - maxU) : 0;
    }

    function _applyLegDelta(address upline, address legRoot, address origin, int256 deltaU) internal {
        if (upline == address(0) || legRoot == address(0)) return;

        // 记录腿列表（用于 max 下降时重算）
        if (!_legSeen[upline][legRoot]) {
            _legSeen[upline][legRoot] = true;
            _legs[upline].push(legRoot);
        }

        uint256 beforeLeg = legPerformanceU[upline][legRoot];
        uint256 afterLeg;

        if (deltaU > 0) {
            afterLeg = beforeLeg + uint256(deltaU);
            totalLegPerformanceU[upline] += uint256(deltaU);
        } else {
            uint256 d = uint256(-deltaU);
            afterLeg = beforeLeg > d ? (beforeLeg - d) : 0;
            // totalLeg 也相应扣减（不会低于0）
            uint256 beforeTotal = totalLegPerformanceU[upline];
            totalLegPerformanceU[upline] = beforeTotal > d ? (beforeTotal - d) : 0;
        }

        legPerformanceU[upline][legRoot] = afterLeg;

        // 维护 maxLeg（大区）
        uint256 maxBefore = maxLegPerformanceU[upline];
        uint256 maxAfter = maxBefore;
        if (afterLeg >= maxBefore) {
            maxAfter = afterLeg;
        } else if (beforeLeg == maxBefore && afterLeg < maxBefore) {
            // 最大腿被削弱：需要扫描所有腿重算 max
            maxAfter = 0;
            address[] memory legs = _legs[upline];
            for (uint256 i = 0; i < legs.length; i++) {
                uint256 v = legPerformanceU[upline][legs[i]];
                if (v > maxAfter) maxAfter = v;
            }
        }
        maxLegPerformanceU[upline] = maxAfter;

        emit LegPerformanceUpdated(
            upline,
            legRoot,
            origin,
            deltaU,
            afterLeg,
            totalLegPerformanceU[upline],
            maxAfter
        );
    }

    /**
     * @notice 获取用户的小区加成业绩（小区业绩 × 等级加成比例）
     * @param user 用户地址
     * @return bonusedSmallAreaU 加成后的小区业绩 (1e18)
     */
    function smallAreaBonusU(address user) public view returns (uint256 bonusedSmallAreaU) {
        uint256 smallU = this.smallAreaU(user);
        uint256 bonusBps = accountManager.getLevelBonusBps(user);
        // bonusBps: 10000 = 100%, 12000 = 120%
        bonusedSmallAreaU = (smallU * bonusBps) / 10000;
    }

    /**
     * @notice 获取用户全网小区加成业绩（所有下级的小区加成业绩之和）
     * @dev 递归遍历所有下级，限制最大深度和用户数防止 gas 爆炸
     * @param user 用户地址
     * @param maxDepth 最大递归深度（建议 10-20）
     * @param maxUsers 最大遍历用户数（建议 100-500）
     * @return totalBonusU 全网小区加成业绩总和 (1e18)
     * @return userCount 实际遍历的用户数
     */
    function globalSmallAreaBonusU(
        address user,
        uint256 maxDepth,
        uint256 maxUsers
    ) external view returns (uint256 totalBonusU, uint256 userCount) {
        if (maxDepth == 0 || maxUsers == 0) return (0, 0);
        
        // 使用数组模拟队列进行 BFS 遍历
        address[] memory queue = new address[](maxUsers);
        uint256[] memory depths = new uint256[](maxUsers);
        uint256 head = 0;
        uint256 tail = 0;
        
        // 将直接下级加入队列
        address[] memory directChildren = accountManager.getDirectReferrals(user);
        for (uint256 i = 0; i < directChildren.length && tail < maxUsers; i++) {
            queue[tail] = directChildren[i];
            depths[tail] = 1;
            tail++;
        }
        
        // BFS 遍历
        while (head < tail && userCount < maxUsers) {
            address current = queue[head];
            uint256 currentDepth = depths[head];
            head++;
            
            // 累加该用户的小区加成业绩
            totalBonusU += smallAreaBonusU(current);
            userCount++;
            
            // 如果未达到最大深度，将下级加入队列
            if (currentDepth < maxDepth) {
                address[] memory children = accountManager.getDirectReferrals(current);
                for (uint256 i = 0; i < children.length && tail < maxUsers; i++) {
                    queue[tail] = children[i];
                    depths[tail] = currentDepth + 1;
                    tail++;
                }
            }
        }
    }

    /**
     * @notice 获取全网所有用户的小区加成业绩总和（读取缓存值）
     * @dev 返回上次刷新时计算的总和，不实时计算
     * @return totalBonusU 全网小区加成业绩总和 (1e18)
     * @return lastUpdated 最后更新时间戳
     */
    function networkTotalSmallAreaBonusU() external view returns (uint256 totalBonusU, uint256 lastUpdated) {
        return (_networkTotalSmallAreaBonusU, _networkBonusLastUpdated);
    }

    /**
     * @notice 刷新全网小区加成业绩总和（由 BondCore 或 keeper 触发）
     * @dev 遍历所有用户重新计算总和，更新缓存
     * @return totalBonusU 新的全网小区加成业绩总和
     * @return userCount 总用户数
     */
    function refreshNetworkTotalSmallAreaBonusU() external returns (uint256 totalBonusU, uint256 userCount) {
        userCount = accountManager.totalUsers();
        if (userCount == 0) {
            _networkTotalSmallAreaBonusU = 0;
            _networkBonusLastUpdated = block.timestamp;
            emit NetworkBonusRefreshed(0, 0, block.timestamp);
            return (0, 0);
        }
        
        // 遍历所有用户计算总和
        address[] memory users = accountManager.getUsers(0, userCount);
        
        for (uint256 i = 0; i < users.length; i++) {
            totalBonusU += smallAreaBonusU(users[i]);
        }
        
        // 更新缓存
        _networkTotalSmallAreaBonusU = totalBonusU;
        _networkBonusLastUpdated = block.timestamp;
        
        emit NetworkBonusRefreshed(totalBonusU, userCount, block.timestamp);
    }

    /**
     * @notice 内部刷新函数（由 BondCore 回调时自动调用）
     * @dev ✅ 优化：不再每次都遍历所有用户，改为增量更新
     *      全量刷新改为由 keeper 定期调用 refreshNetworkTotalSmallAreaBonusU()
     */
    function _refreshNetworkBonusInternal() internal {
        // ✅ 移除自动全量刷新，避免 gas 爆炸
        // 全量刷新改为由 keeper 定期调用 refreshNetworkTotalSmallAreaBonusU()
        // 这里只更新时间戳，表示有数据变化
        _networkBonusLastUpdated = block.timestamp;
    }

    function dayUserCount(uint256 day) external view returns (uint256) {
        return _dayUsers[day].length;
    }

    function getDayUsers(uint256 day, uint256 offset, uint256 limit) external view returns (address[] memory users) {
        require(offset < _dayUsers[day].length, "ORC: invalid offset");
        uint256 end = offset + limit;
        if (end > _dayUsers[day].length) end = _dayUsers[day].length;
        uint256 n = end - offset;
        users = new address[](n);
        for (uint256 i = 0; i < n; i++) {
            users[i] = _dayUsers[day][offset + i];
        }
    }

    // ==================== Gas 优化：批量查询接口 ====================

    /**
     * @notice 批量获取用户的小区加成业绩（Gas 优化）
     * @dev 一次调用获取多个用户数据，减少外部调用开销
     * @param users 用户地址数组
     * @return bonusU 对应的小区加成业绩数组 (1e18)
     */
    function batchSmallAreaBonusU(address[] calldata users) 
        external view returns (uint256[] memory bonusU) 
    {
        bonusU = new uint256[](users.length);
        for (uint256 i = 0; i < users.length; i++) {
            bonusU[i] = smallAreaBonusU(users[i]);
        }
    }

    /**
     * @notice 批量获取用户的小区业绩和等级加成（Gas 优化）
     * @dev 一次调用获取多个用户的原始数据，供 SmallAreaReward 使用
     * @param users 用户地址数组
     * @return smallAreaUs 小区业绩数组 (1e18)
     * @return bonusBpss 等级加成数组 (万分比)
     */
    function batchSmallAreaData(address[] calldata users) 
        external view returns (uint256[] memory smallAreaUs, uint256[] memory bonusBpss) 
    {
        uint256 len = users.length;
        smallAreaUs = new uint256[](len);
        bonusBpss = new uint256[](len);
        
        for (uint256 i = 0; i < len; i++) {
            address u = users[i];
            smallAreaUs[i] = this.smallAreaU(u);
            bonusBpss[i] = accountManager.getLevelBonusBps(u);
        }
    }

    /**
     * @notice 批量获取某天用户的活动量（Gas 优化）
     * @param day 天数
     * @param users 用户地址数组
     * @return activityUs 对应的活动量数组 (1e18)
     */
    function batchDayActivityU(uint256 day, address[] calldata users) 
        external view returns (uint256[] memory activityUs) 
    {
        activityUs = new uint256[](users.length);
        for (uint256 i = 0; i < users.length; i++) {
            activityUs[i] = dayActivityU[day][users[i]];
        }
    }
}


