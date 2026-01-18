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
interface IUserWalletDappRecorderNR {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

interface IAccountManagerWalletNR {
    function getWallet(address user) external view returns (address);
}

interface INodeManagerViewNR {
    // holders 分页（用于链上分批计算）
    function holdersCount() external view returns (uint256);
    function getHolders(uint256 offset, uint256 limit) external view returns (address[] memory users);

    // shares
    function userNodes(address user) external view returns (uint256 smallShares, uint256 bigShares);

    // config（只需要 rewardWeight）
    function nodeConfigs(uint8 nodeType) external view returns (uint256 maxSupply, uint256 totalSold, uint256 rewardWeight);

    // 总权重
    function totalSmallWeight() external view returns (uint256);
    function totalBigWeight() external view returns (uint256);

    // 取 AccountManager
    function accountManager() external view returns (address);
}

/// @notice BondCore 接口：检查用户活跃订单
interface IBondCoreActiveBonds {
    function getActiveBondCount(address user) external view returns (uint256);
}

/**
 * @title NodeReward
 * @notice B2：节点动态奖励模块（把 RD 的 8% 节点桶按份额/权重分配到每个节点持有人）
 *
 * 工作方式（MVP）：
 * 1) RewardDistributor.finalizeDay() 把当天节点奖励（小5%+大3%）转入本合约，并调用 notifyDay()
 * 2) owner 调用 computeDay(day, maxHolders) 分批计算 pending（按份额×权重）
 * 3) 用户调用 claim(day, kind, wallet) 领取（msg.sender 必须是 wallet.user()）
 */
contract NodeReward is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;

    uint8 public constant KIND_NODE_SMALL = 0;
    uint8 public constant KIND_NODE_BIG = 1;

    address public LCV;
    address public rewardDistributor;
    INodeManagerViewNR public nodeManager;
    IAccountManagerWalletNR public accountManager;
    
    /// @notice BondCore 地址（用于检查用户是否有活跃订单）
    address public bondCore;
    
    /// @notice 国库地址（用于接收无法分配的奖励）
    address public treasury;

    mapping(uint256 => uint256) public dayPriceU; // day => U/LCV (1e18)
    mapping(uint256 => uint256) public dayAvailable; // day => remaining claimable total (small+big)

    mapping(uint256 => mapping(uint8 => uint256)) public kindAvailable; // day => kind => remaining
    mapping(uint256 => mapping(uint8 => mapping(address => uint256))) public pending; // day => kind => wallet => amount
    /// @notice day => kind => wallet => 已发放到 wallet 的总量（用于前端显示“累计收益”）
    mapping(uint256 => mapping(uint8 => mapping(address => uint256))) public claimedAmount;
    mapping(uint256 => uint256) public computeCursor; // day => next holder index

    /// @notice day/kind 下有哪些钱包拿到了额度（用于批量自动发放）
    mapping(uint256 => mapping(uint8 => address[])) private _dayWallets;
    mapping(uint256 => mapping(uint8 => mapping(address => bool))) private _walletSeen;

    /// @notice ✅ 前端友好：记录"某钱包在某 kind 下有哪些 day 的锁仓订单"（用于分页展示）
    mapping(uint8 => mapping(address => uint256[])) private _walletDays;
    mapping(uint8 => mapping(address => mapping(uint256 => bool))) private _walletDaySeen;

    event DayNotified(uint256 indexed day, uint256 smallAmount, uint256 bigAmount, uint256 priceU, uint256 newAvailable);
    event Computed(uint256 indexed day, uint256 processedHolders, uint256 newCursor);
    event Released(uint256 indexed day, uint8 indexed kind, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);

    modifier onlyDistributor() {
        require(msg.sender == rewardDistributor, "NR: not distributor");
        _;
    }

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address lcvToken, address distributor, address nodeManager_) external initializer {
        require(owner_ != address(0), "NR: zero owner");
        require(lcvToken != address(0), "NR: zero LCV");
        require(distributor != address(0), "NR: zero distributor");
        require(nodeManager_ != address(0), "NR: zero nodeManager");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        rewardDistributor = distributor;
        nodeManager = INodeManagerViewNR(nodeManager_);
        address am = INodeManagerViewNR(nodeManager_).accountManager();
        require(am != address(0), "NR: zero AM");
        accountManager = IAccountManagerWalletNR(am);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    /// @notice Admin: 手动设置节点奖励池（用于修复历史数据）
    /// @dev 仅在 notifyDay 未能正确执行时使用
    function adminSetNodePool(
        uint256 day,
        uint256 smallAmount,
        uint256 bigAmount,
        uint256 priceU
    ) external onlyOwner {
        require(priceU > 0, "NR: zero price");
        require(smallAmount > 0 || bigAmount > 0, "NR: zero amount");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        }

        uint256 total = smallAmount + bigAmount;
        dayAvailable[day] += total;
        if (smallAmount > 0) kindAvailable[day][KIND_NODE_SMALL] += smallAmount;
        if (bigAmount > 0) kindAvailable[day][KIND_NODE_BIG] += bigAmount;

        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "NR: insufficient LCV");

        emit DayNotified(day, smallAmount, bigAmount, priceU, dayAvailable[day]);
    }

    /// @notice Admin: 重置 computeCursor（用于修复历史数据后重新分配）
    function adminResetComputeCursor(uint256 day) external onlyOwner {
        computeCursor[day] = 0;
    }

    /// @notice Admin: 设置 BondCore 地址（用于检查用户活跃订单）
    function setBondCore(address _bondCore) external onlyOwner {
        require(_bondCore != address(0), "NR: zero bondCore");
        bondCore = _bondCore;
    }

    /// @notice Admin: 设置 NodeManager 地址
    function setNodeManager(address _nm) external onlyOwner {
        require(_nm != address(0), "NR: zero NM");
        nodeManager = INodeManagerViewNR(_nm);
    }

    /// @notice Admin: 设置 AccountManager 地址
    function setAccountManager(address _am) external onlyOwner {
        require(_am != address(0), "NR: zero AM");
        accountManager = IAccountManagerWalletNR(_am);
    }

    /// @notice Admin: 设置国库地址（接收无法分配的奖励）
    function setTreasury(address _treasury) external onlyOwner {
        require(_treasury != address(0), "NR: zero treasury");
        treasury = _treasury;
    }

    /// @notice Admin: 补录 notifyDay（用于修复数据）
    function adminNotifyDay(uint256 day, uint256 smallAmount, uint256 bigAmount, uint256 priceU) external onlyOwner {
        require(priceU > 0, "NR: zero price");
        require(smallAmount > 0 || bigAmount > 0, "NR: zero amount");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        }

        uint256 total = smallAmount + bigAmount;
        dayAvailable[day] += total;
        if (smallAmount > 0) kindAvailable[day][KIND_NODE_SMALL] += smallAmount;
        if (bigAmount > 0) kindAvailable[day][KIND_NODE_BIG] += bigAmount;
    }

    /// @notice Admin: 迁移旧数据到 _walletDays（升级后一次性调用）
    function migrateWalletDays(uint256 day, uint8 kind, address[] calldata wallets) external onlyOwner {
        for (uint256 i = 0; i < wallets.length; i++) {
            address w = wallets[i];
            if (pending[day][kind][w] > 0 || claimedAmount[day][kind][w] > 0) {
                if (!_walletDaySeen[kind][w][day]) {
                    _walletDaySeen[kind][w][day] = true;
                    _walletDays[kind][w].push(day);
                }
            }
        }
    }

    struct _ComputeVars {
        uint256 day;
        uint256 smallPool;
        uint256 bigPool;
        uint256 totalSmall;
        uint256 totalBig;
        uint256 wSmall;
        uint256 wBig;
    }

    /**
     * @notice 由 RewardDistributor 调用：记录当日节点奖励入库
     * @dev 小/大节点两桶合计写入 dayAvailable，并分别写入 kindAvailable
     */
    function notifyDay(uint256 day, uint256 smallAmount, uint256 bigAmount, uint256 priceU) external onlyDistributor {
        require(priceU > 0, "NR: zero price");
        require(smallAmount > 0 || bigAmount > 0, "NR: zero amount");

        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        } else {
            require(dayPriceU[day] == priceU, "NR: price mismatch");
        }

        uint256 total = smallAmount + bigAmount;
        dayAvailable[day] += total;
        if (smallAmount > 0) kindAvailable[day][KIND_NODE_SMALL] += smallAmount;
        if (bigAmount > 0) kindAvailable[day][KIND_NODE_BIG] += bigAmount;

        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "NR: insufficient LCV");

        emit DayNotified(day, smallAmount, bigAmount, priceU, dayAvailable[day]);
    }

    /**
     * @notice 分批计算 pending（按份额×权重）
     * @dev 计算公式：
     * - smallWeight = smallShares * smallRewardWeight
     * - rewardSmall = smallPool * smallWeight / totalSmallWeight
     * 大节点同理。
     */
    /// @notice ✅ A方案：permissionless 懒结算可分批推进
    function computeDay(uint256 day, uint256 maxHolders) external {
        require(dayPriceU[day] > 0, "NR: day not notified");
        require(maxHolders > 0, "NR: zero maxHolders");

        _ComputeVars memory v;
        v.day = day;
        v.smallPool = kindAvailable[day][KIND_NODE_SMALL];
        v.bigPool = kindAvailable[day][KIND_NODE_BIG];
        require(v.smallPool > 0 || v.bigPool > 0, "NR: zero pool");

        uint256 n = nodeManager.holdersCount();
        uint256 cur = computeCursor[day];
        require(cur < n, "NR: done");

        uint256 end = cur + maxHolders;
        if (end > n) end = n;

        address[] memory users = nodeManager.getHolders(cur, end - cur);

        (, , v.wSmall) = nodeManager.nodeConfigs(0); // SMALL
        (, , v.wBig) = nodeManager.nodeConfigs(1); // BIG

        v.totalSmall = nodeManager.totalSmallWeight();
        v.totalBig = nodeManager.totalBigWeight();

        // 如果某一侧池子>0，但总权重=0，则无法分配（属于配置/数据错误）
        if (v.smallPool > 0) require(v.totalSmall > 0, "NR: zero small weight");
        if (v.bigPool > 0) require(v.totalBig > 0, "NR: zero big weight");

        for (uint256 i = 0; i < users.length; i++) {
            _applyUser(users[i], v);
        }

        computeCursor[day] = end;
        emit Computed(day, users.length, end);
    }

    function _applyUser(address u, _ComputeVars memory v) internal {
        address wallet = accountManager.getWallet(u);
        if (wallet == address(0)) return;

        (uint256 sShares, uint256 bShares) = nodeManager.userNodes(u);

        // ✅ 检查用户是否有活跃订单（未到期订单）
        bool hasActiveBonds = true;
        if (bondCore != address(0)) {
            hasActiveBonds = IBondCoreActiveBonds(bondCore).getActiveBondCount(u) > 0;
        }

        if (v.smallPool > 0 && sShares > 0) {
            uint256 sw = sShares * v.wSmall;
            uint256 r = (v.smallPool * sw) / v.totalSmall;
            if (r > 0) {
                if (hasActiveBonds) {
                    // 有活跃订单，正常分配
                    pending[v.day][KIND_NODE_SMALL][wallet] += r;
                    _rememberWallet(v.day, KIND_NODE_SMALL, wallet);
                } else if (treasury != address(0)) {
                    // ✅ 没有活跃订单，奖励转到国库
                    pending[v.day][KIND_NODE_SMALL][treasury] += r;
                    _rememberWallet(v.day, KIND_NODE_SMALL, treasury);
                }
            }
        }

        if (v.bigPool > 0 && bShares > 0) {
            uint256 bw = bShares * v.wBig;
            uint256 r2 = (v.bigPool * bw) / v.totalBig;
            if (r2 > 0) {
                if (hasActiveBonds) {
                    // 有活跃订单，正常分配
                    pending[v.day][KIND_NODE_BIG][wallet] += r2;
                    _rememberWallet(v.day, KIND_NODE_BIG, wallet);
                } else if (treasury != address(0)) {
                    // ✅ 没有活跃订单，奖励转到国库
                    pending[v.day][KIND_NODE_BIG][treasury] += r2;
                    _rememberWallet(v.day, KIND_NODE_BIG, treasury);
                }
            }
        }
    }

    /// @notice ✅ 自动发放：把可释放金额转入 wallet（任何人可调用）
    function release(uint256 day, uint8 kind, address wallet) public nonReentrant {
        require(kind == KIND_NODE_SMALL || kind == KIND_NODE_BIG, "NR: bad kind");
        require(wallet != address(0), "NR: zero wallet");

        uint256 amountLCV = pending[day][kind][wallet];
        require(amountLCV > 0, "NR: nothing");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "NR: day not notified");

        // 保护：若 available 不足（理论不该发生），按最小值释放，剩余保留在 pending
        uint256 availKind = kindAvailable[day][kind];
        uint256 availDay = dayAvailable[day];
        if (amountLCV > availKind) amountLCV = availKind;
        if (amountLCV > availDay) amountLCV = availDay;
        require(amountLCV > 0, "NR: insufficient available");

        address u = IUserWalletDappRecorderNR(wallet).user();

        pending[day][kind][wallet] -= amountLCV;
        claimedAmount[day][kind][wallet] += amountLCV;
        kindAvailable[day][kind] -= amountLCV;
        dayAvailable[day] -= amountLCV;

        IERC20(LCV).safeTransfer(wallet, amountLCV);
        IUserWalletDappRecorderNR(wallet).recordDappLCV(amountLCV, priceU);

        emit Released(day, kind, wallet, u, amountLCV, priceU);
    }

    /// @notice 兼容旧前端：claim 等价于 release
    function claim(uint256 day, uint8 kind, address wallet) external {
        release(day, kind, wallet);
    }

    /// @notice ✅ 批量自动发放（按 day/kind 的钱包列表分页处理）
    function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit) external {
        require(kind == KIND_NODE_SMALL || kind == KIND_NODE_BIG, "NR: bad kind");
        require(limit > 0, "NR: zero limit");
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
        // ✅ 同时记录到 _walletDays，方便前端按钱包查询
        if (!_walletDaySeen[kind][wallet][day]) {
            _walletDaySeen[kind][wallet][day] = true;
            _walletDays[kind][wallet].push(day);
        }
    }

    // =========================
    // 前端：锁仓订单列表（分页）
    // =========================

    /// @notice 某钱包在某 kind 下"有多少个 day 锁仓订单"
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

    /// @notice 前端读取单笔"锁仓订单"详情（day + kind + wallet）
    function getLockOrder(uint256 day, uint8 kind, address wallet)
        external
        view
        returns (uint256 entitlementLCV, uint256 claimedLCV, uint256 priceU_)
    {
        entitlementLCV = pending[day][kind][wallet];
        claimedLCV = claimedAmount[day][kind][wallet];
        priceU_ = dayPriceU[day];
    }
}


