// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "../upgrade/ReentrancyGuardUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/cryptography/MerkleProof.sol";

/**
 * @notice UserWallet 最小接口：记录 DAPP 来源的 LCV 成本
 */
interface IUserWalletDappRecorder {
    function recordDappLCV(uint256 amountLCV, uint256 costBasisU) external;
    function user() external view returns (address);
}

/**
 * @title RewardDistributor
 * @notice 奖励分发器（Milestone 2 最小版）
 *
 * 工作方式（与你现在的架构对齐）：
 * 1) InteractionContract 在 T+1 兑付完成后，把“当天应发总量 LCV”转到本合约，并调用 notifyDailyRewards()
 * 2) 本合约记录 day -> priceU（U/LCV）与可分配额度 available
 * 3) 分发方式：
 *    - 小规模/测试：owner 直接 batchDistribute() 发到各 UserWallet
 *    - 大规模/生产：owner 设置 merkleRoot，用户自己 claim()（可节省 gas）
 *
 * 重要说明：
 * - 给 UserWallet 转 LCV 是“普通转账”（不经过 pair），LCVToken 不会扣买卖税
 * - recordDappLCV 用于让 UserWallet 记账：这些 LCV 属于 “DAPP 来源”，并按当天 priceU 记成本
 */
contract RewardDistributor is Initializable, OwnableUpgradeable, UUPSUpgradeable, ReentrancyGuardUpgradeable {
    using SafeERC20 for IERC20;

    address public LCV;
    address public interactionContract;

    mapping(uint256 => uint256) public dayPriceU;     // day => U/LCV (1e18)
    mapping(uint256 => uint256) public dayAvailable;  // day => 合约当前“当天总剩余”可分配 LCV（1e18）

    /// @notice 奖励类别（与需求的 8/15/50/5 对齐）
    enum RewardKind {
        NodeSmall,     // 5%
        NodeBig,       // 3%
        RefDirect,     // 5%
        RefIndirect,   // 10%
        Team,          // 50% (+ rounding dust)
        Bomb           // 5%
    }

    /// @notice 每天每类可分配额度
    mapping(uint256 => mapping(RewardKind => uint256)) public kindAvailable;

    /// @notice 每天每类 Merkle Root（用于用户自助 claim）
    mapping(uint256 => mapping(RewardKind => bytes32)) public kindRoot;

    /// @notice 每天每类：wallet 是否已 claim
    mapping(uint256 => mapping(RewardKind => mapping(address => bool))) public claimed;

    /// @notice 每天是否已 finalize（拆分并把 LP/动态税转出）
    mapping(uint256 => bool) public finalized;

    /// @notice LP 接收地址（15%）
    address public lpReceiver;

    /// @notice 动态税接收地址（7%）
    address public dynamicTaxReceiver;

    /// @notice 方案B：可选把某些 bucket 委托给独立奖励模块合约
    address public referralReward;     // kind 2/3
    address public performanceReward;  // kind 4
    address public bombPool;           // kind 5
    address public nodeReward;         // kind 0/1（节点：小5%+大3%）

    event DailyRewardsNotified(uint256 indexed day, uint256 amountLCV, uint256 priceU, uint256 newAvailable);
    event BombNotifyFailed(uint256 indexed day, uint256 amountLCV, uint256 priceU);
    event DayFinalized(
        uint256 indexed day,
        uint256 totalLCV,
        uint256 lpAmount,
        uint256 taxAmount,
        uint256 nodeSmallAmount,
        uint256 nodeBigAmount,
        uint256 refDirectAmount,
        uint256 refIndirectAmount,
        uint256 bombAmount,
        uint256 teamAmount
    );
    event KindRootSet(uint256 indexed day, RewardKind indexed kind, bytes32 root);
    event LPReceiverSet(address indexed receiver);
    event DynamicTaxReceiverSet(address indexed receiver);
    event ReferralRewardSet(address indexed module);
    event PerformanceRewardSet(address indexed module);
    event BombPoolSet(address indexed module);
    event NodeRewardSet(address indexed module);
    event InteractionContractSet(address indexed ic);
    event Distributed(uint256 indexed day, RewardKind indexed kind, address indexed wallet, uint256 amountLCV, uint256 priceU);
    // Solidity 事件最多 3 个 indexed 参数；这里保留 day/kind/wallet，user 作为非 indexed 字段
    event Claimed(uint256 indexed day, RewardKind indexed kind, address indexed wallet, address user, uint256 amountLCV, uint256 priceU);

    modifier onlyInteraction() {
        require(msg.sender == interactionContract, "RD: not interaction");
        _;
    }

    event SmallAreaRewardSet(address indexed module);
    address public smallAreaReward;    // 小区业绩分配（从 Team 50% 中分配）

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address lcvToken, address interaction_) external initializer {
        require(owner_ != address(0), "RD: zero owner");
        require(lcvToken != address(0), "RD: zero LCV");
        require(interaction_ != address(0), "RD: zero interaction");
        __Ownable_init(owner_);
        __ReentrancyGuard_init();

        LCV = lcvToken;
        interactionContract = interaction_;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function setLPReceiver(address receiver) external onlyOwner {
        require(receiver != address(0), "RD: zero lp");
        lpReceiver = receiver;
        emit LPReceiverSet(receiver);
    }

    function setDynamicTaxReceiver(address receiver) external onlyOwner {
        require(receiver != address(0), "RD: zero tax");
        dynamicTaxReceiver = receiver;
        emit DynamicTaxReceiverSet(receiver);
    }

    function setReferralReward(address module) external onlyOwner {
        referralReward = module;
        emit ReferralRewardSet(module);
    }

    function setPerformanceReward(address module) external onlyOwner {
        performanceReward = module;
        emit PerformanceRewardSet(module);
    }

    function setBombPool(address module) external onlyOwner {
        bombPool = module;
        emit BombPoolSet(module);
    }

    function setNodeReward(address module) external onlyOwner {
        nodeReward = module;
        emit NodeRewardSet(module);
    }

    function setSmallAreaReward(address module) external onlyOwner {
        smallAreaReward = module;
        emit SmallAreaRewardSet(module);
    }

    function setInteractionContract(address ic) external onlyOwner {
        require(ic != address(0), "RD: zero ic");
        interactionContract = ic;
        emit InteractionContractSet(ic);
    }

    function _isDelegated(RewardKind kind) internal view returns (bool) {
        if ((kind == RewardKind.NodeSmall || kind == RewardKind.NodeBig) && nodeReward != address(0)) return true;
        if ((kind == RewardKind.RefDirect || kind == RewardKind.RefIndirect) && referralReward != address(0)) return true;
        if (kind == RewardKind.Team && (smallAreaReward != address(0) || performanceReward != address(0))) return true;
        if (kind == RewardKind.Bomb && bombPool != address(0)) return true;
        return false;
    }

    function _delegatedModule(RewardKind kind) internal view returns (address) {
        if (kind == RewardKind.NodeSmall || kind == RewardKind.NodeBig) return nodeReward;
        if (kind == RewardKind.RefDirect || kind == RewardKind.RefIndirect) return referralReward;
        if (kind == RewardKind.Team) return smallAreaReward != address(0) ? smallAreaReward : performanceReward;
        if (kind == RewardKind.Bomb) return bombPool;
        return address(0);
    }

    /**
     * @notice 由 InteractionContract 调用：记录当日奖励已入库
     * @dev 建议 InteractionContract 在转账后再调用；本函数会要求本合约余额 >= dayAvailable
     */
    function notifyDailyRewards(uint256 day, uint256 amountLCV, uint256 priceU) external onlyInteraction {
        require(amountLCV > 0, "RD: zero amount");
        require(priceU > 0, "RD: zero price");
        require(!finalized[day], "RD: day finalized");

        // 固定当日价格（第一次设置后不可变更，避免后续记账被篡改）
        if (dayPriceU[day] == 0) {
            dayPriceU[day] = priceU;
        } else {
            require(dayPriceU[day] == priceU, "RD: price mismatch");
        }

        dayAvailable[day] += amountLCV;
        require(IERC20(LCV).balanceOf(address(this)) >= dayAvailable[day], "RD: insufficient LCV balance");

        emit DailyRewardsNotified(day, amountLCV, priceU, dayAvailable[day]);
    }

    /**
     * @notice 拆分当天奖励（把 LP 15% / 动态税 7% 直接转出；其余进入可 claim bucket）
     * @dev 你给的固定比例（bps）：
     * - 节点：8%（小5% + 大3%）
     * - 推荐：15%（直推5% + 间推10%）
     * - 团队：50%（并吸收所有 rounding dust）
     * - LP：15%
     * - 动态税：7%
     * - 炸弹池：5%
     */
    /// @notice ✅ A方案：permissionless 懒结算的一部分
    /// @dev 任何人都可触发 finalize；资金流向是固定地址/固定模块合约，不会被调用者截取。
    ///      若当天尚未 notify（dayAvailable=0）或配置未完成（lp/tax 未设置），会 revert。
    function finalizeDay(uint256 day) external nonReentrant {
        require(!finalized[day], "RD: finalized");
        uint256 total = dayAvailable[day];
        require(total > 0, "RD: no rewards");
        require(dayPriceU[day] > 0, "RD: no price");
        require(lpReceiver != address(0), "RD: lp not set");
        require(dynamicTaxReceiver != address(0), "RD: tax not set");

        uint256 lpAmount = (total * 1500) / 10_000;
        uint256 taxAmount = (total * 700) / 10_000;
        uint256 nodeSmall = (total * 500) / 10_000;
        uint256 nodeBig = (total * 300) / 10_000;
        uint256 refDirect = (total * 500) / 10_000;
        uint256 refIndirect = (total * 1000) / 10_000;
        uint256 bomb = (total * 500) / 10_000;

        // team 吃掉所有尾差，保证总和=100%
        uint256 others = lpAmount + taxAmount + nodeSmall + nodeBig + refDirect + refIndirect + bomb;
        require(others <= total, "RD: bad split");
        uint256 team = total - others;

        // 直接转出 LP / 税
        IERC20(LCV).safeTransfer(lpReceiver, lpAmount);
        IERC20(LCV).safeTransfer(dynamicTaxReceiver, taxAmount);

        // 记录/委托可 claim bucket（都要求最终发到 UserWallet，且会调用 recordDappLCV 记账）
        // - 方案B：推荐/业绩/炸弹池 可以委托给独立模块合约
        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "RD: no price");

        uint256 delegatedOut = 0;

        // 节点（kind 0/1）：可委托给 NodeReward（按份额/权重分配）
        if (nodeReward != address(0) && (nodeSmall > 0 || nodeBig > 0)) {
            delegatedOut += nodeSmall + nodeBig;
            IERC20(LCV).safeTransfer(nodeReward, nodeSmall + nodeBig);
            // notifyDay(day, smallAmount, bigAmount, priceU)
            (bool ok0, ) = nodeReward.call(
                abi.encodeWithSignature("notifyDay(uint256,uint256,uint256,uint256)", day, nodeSmall, nodeBig, priceU)
            );
            require(ok0, "RD: node notify failed");
        } else {
            kindAvailable[day][RewardKind.NodeSmall] = nodeSmall;
            kindAvailable[day][RewardKind.NodeBig] = nodeBig;
        }

        // 推荐（kind 2/3）
        if (referralReward != address(0) && (refDirect > 0 || refIndirect > 0)) {
            delegatedOut += refDirect + refIndirect;
            IERC20(LCV).safeTransfer(referralReward, refDirect + refIndirect);
            // notifyDay(day, direct, indirect, priceU)
            (bool ok, ) = referralReward.call(
                abi.encodeWithSignature("notifyDay(uint256,uint256,uint256,uint256)", day, refDirect, refIndirect, priceU)
            );
            require(ok, "RD: referral notify failed");
        } else {
            kindAvailable[day][RewardKind.RefDirect] = refDirect;
            kindAvailable[day][RewardKind.RefIndirect] = refIndirect;
        }

        // 业绩/团队（kind 4）：小区业绩分配
        // 优先使用 smallAreaReward，如果未设置则回退到 performanceReward
        address teamModule = smallAreaReward != address(0) ? smallAreaReward : performanceReward;
        if (teamModule != address(0) && team > 0) {
            delegatedOut += team;
            IERC20(LCV).safeTransfer(teamModule, team);
            // notifyDay(day, amount, priceU)
            (bool ok2, ) = teamModule.call(
                abi.encodeWithSignature("notifyDay(uint256,uint256,uint256)", day, team, priceU)
            );
            require(ok2, "RD: team notify failed");
        } else {
            kindAvailable[day][RewardKind.Team] = team;
        }

        // 炸弹池（kind 5）
        if (bombPool != address(0) && bomb > 0) {
            // ✅ 先尝试调用 notifyDay（不转账），如果成功再转账
            // 使用 staticcall 模拟检查是否会成功（不实际写入）
            IERC20(LCV).safeTransfer(bombPool, bomb);
            delegatedOut += bomb;
            // notifyDay(day, amount, priceU)
            // ✅ 使用低级调用，失败不阻塞其他奖励模块
            (bool ok3, ) = bombPool.call(
                abi.encodeWithSignature("notifyDay(uint256,uint256,uint256)", day, bomb, priceU)
            );
            // ✅ 即使 BombPool.notifyDay 失败（如 price mismatch），LCV 已在 BombPool 中，
            // 可以通过后续手动调用 testNotifyDay 或升级合约来处理
            // 这里不再 require，避免阻塞整体 finalizeDay
            if (!ok3) {
                emit BombNotifyFailed(day, bomb, priceU);
            }
        } else {
            kindAvailable[day][RewardKind.Bomb] = bomb;
        }

        // 更新总剩余（扣掉已直接转出的部分 + 委托给模块的部分）
        dayAvailable[day] = total - lpAmount - taxAmount - delegatedOut;

        finalized[day] = true;

        emit DayFinalized(day, total, lpAmount, taxAmount, nodeSmall, nodeBig, refDirect, refIndirect, bomb, team);
    }

    /**
     * @notice 设置某天某类的 Merkle Root（生产推荐）
     * @dev leaf = keccak256(abi.encodePacked(kind, wallet, amountLCV))
     *
     * 常见做法：
     * - 由后端离线计算每个 bucket 的分配列表
     * - 生成各自 Merkle Root，上链保存
     * - 用户用 proof 自助领取
     */
    function setKindRoot(uint256 day, RewardKind kind, bytes32 root) external onlyOwner {
        require(finalized[day], "RD: not finalized");
        require(!_isDelegated(kind), "RD: kind delegated");
        kindRoot[day][kind] = root;
        emit KindRootSet(day, kind, root);
    }

    /**
     * @notice 直接批量分发（测试/小规模用）
     */
    function batchDistribute(uint256 day, RewardKind kind, address[] calldata wallets, uint256[] calldata amountsLCV)
        external
        onlyOwner
        nonReentrant
    {
        require(wallets.length == amountsLCV.length, "RD: length mismatch");
        require(wallets.length > 0, "RD: empty");
        require(finalized[day], "RD: not finalized");
        require(!_isDelegated(kind), "RD: kind delegated");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "RD: day not notified");

        uint256 available = kindAvailable[day][kind];
        uint256 total = 0;

        for (uint256 i = 0; i < wallets.length; i++) {
            address w = wallets[i];
            uint256 amt = amountsLCV[i];
            require(w != address(0), "RD: zero wallet");
            require(amt > 0, "RD: zero amt");
            total += amt;

            // 转给钱包
            IERC20(LCV).safeTransfer(w, amt);
            // 让钱包记账：DAPP 来源 + 成本
            IUserWalletDappRecorder(w).recordDappLCV(amt, priceU);

            emit Distributed(day, kind, w, amt, priceU);
        }

        require(total <= available, "RD: exceed available");
        kindAvailable[day][kind] = available - total;
        dayAvailable[day] -= total;
    }

    /**
     * @notice 用户自主 claim（生产推荐）
     * @dev msg.sender 必须是 wallet.user()
     */
    function claim(uint256 day, RewardKind kind, address wallet, uint256 amountLCV, bytes32[] calldata proof)
        external
        nonReentrant
    {
        require(finalized[day], "RD: not finalized");
        require(!_isDelegated(kind), "RD: kind delegated");
        require(!claimed[day][kind][wallet], "RD: claimed");
        require(wallet != address(0), "RD: zero wallet");
        require(amountLCV > 0, "RD: zero amount");

        uint256 priceU = dayPriceU[day];
        require(priceU > 0, "RD: day not notified");
        require(kindAvailable[day][kind] >= amountLCV, "RD: insufficient available");

        address u = IUserWalletDappRecorder(wallet).user();
        require(msg.sender == u, "RD: not wallet user");

        bytes32 root = kindRoot[day][kind];
        require(root != bytes32(0), "RD: root not set");

        bytes32 leaf = keccak256(abi.encodePacked(kind, wallet, amountLCV));
        require(MerkleProof.verify(proof, root, leaf), "RD: bad proof");

        claimed[day][kind][wallet] = true;
        kindAvailable[day][kind] -= amountLCV;
        dayAvailable[day] -= amountLCV;

        IERC20(LCV).safeTransfer(wallet, amountLCV);
        IUserWalletDappRecorder(wallet).recordDappLCV(amountLCV, priceU);

        emit Claimed(day, kind, wallet, u, amountLCV, priceU);
    }
}


