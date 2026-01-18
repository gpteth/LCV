// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/math/Math.sol";

/// @notice InteractionContract 的最小接口（避免强耦合 & 便于测试）
interface IInteractionContractForWallet {
    function rewardReceiver() external view returns (address);
    function rewardRecorders(address recorder) external view returns (bool);
    // ✅ 方案2：用户自助授权系统合约（白名单）
    function walletOperators(address operator) external view returns (bool);
    function executeSellForWallet(address user, uint256 sellAmount, uint256 otherUsed, uint256 dappUsed) external;
}

/**
 * @title UserWallet
 * @notice 用户钱包合约 - UUPS 可升级代理
 * @dev 每个用户拥有独立的钱包合约，用于：
 * 1. 资金隔离（EPH、LCV等）
 * 2. DAPP来源LCV追踪（用于盈利税计算）
 * 3. 内部USDT余额管理（纯记账）
 * 4. 动态授权管理
 * 
 * 设计特点：
 * - UUPS Proxy：可升级，owner控制升级
 * - 动态授权：管理员可添加/移除授权合约
 * - DAPP来源追踪：记录LCV成本基础，计算盈利税
 * - 内部余额：U计价的虚拟余额，用于债券系统
 */
contract UserWallet is Initializable, UUPSUpgradeable, OwnableUpgradeable {
    using SafeERC20 for IERC20;
    using Math for uint256;
    
    /// ===========================================
    /// 常量
    /// ===========================================
    
    /// @notice 盈利税率：25%
    uint256 public constant PROFIT_TAX_RATE = 25;
    
    /// ===========================================
    /// 状态变量
    /// ===========================================
    
    /// @notice 用户 EOA（业务操作者）
    address public user;

    /// @notice EPH 代币地址
    address public EPH;

    /// @notice LCV 代币地址
    address public LCV;

    /// @notice 交互合约地址（执行代理卖出、收盈利税LCV作为储备）
    address public interactionContract;
    
    /// @notice 授权合约映射（这些合约可以操作钱包）
    mapping(address => bool) public authorizedContracts;
    
    /// @notice 内部“本金 U”余额（纯记账，18位小数）
    /// 口径：BondCore 把用户“可领取本金”转入到这里，用于 useInternal=true 扣款（先扣本金）
    uint256 public internalPrincipalU;

    /// @notice 内部“利息/收益 U”余额（纯记账，18位小数）
    /// 口径：BondCore 把用户“可领取利息/收益”转入到这里，用于 useInternal=true 扣款（本金不够再扣利息）
    uint256 public internalInterestU;

    /// @notice 其他来源 LCV 余额（100%盈利）
    uint256 public otherSourceLCVBalance;

    /// @notice DAPP 来源 LCV 余额
    uint256 public dappSourceLCVBalance;

    /// @notice DAPP 来源累计成本（U 计价，1e18）
    uint256 public dappSourceTotalCostU;

    /// @notice Swap 来源 LCV 余额（用户通过 Swap 购买的 LCV）
    uint256 public swapSourceLCVBalance;

    /// @notice Swap 来源累计成本（U 计价，1e18）
    uint256 public swapSourceTotalCostU;
    
    /// ===========================================
    /// 事件
    /// ===========================================
    
    event Initialized(address indexed owner, address indexed user, address eph, address lcv, address interaction);
    event AuthorizedContractAdded(address indexed contractAddress);
    event AuthorizedContractRemoved(address indexed contractAddress);
    event UserAuthorizedSystemContractSet(address indexed user, address indexed contractAddress, bool enabled);
    event EPHDeposited(address indexed from, uint256 amount);
    event EPHWithdrawn(address indexed to, uint256 amount);
    event OtherLCVDeposited(address indexed from, uint256 amount);
    event DappLCVRecorded(uint256 amount, uint256 priceU, uint256 newDappBalance, uint256 newTotalCostU);
    event SwapLCVRecorded(uint256 amount, uint256 priceU, uint256 newSwapBalance, uint256 newTotalCostU);
    event SoldLCV(uint256 sellAmount, uint256 otherUsed, uint256 combinedUsed);
    event InternalPrincipalUAdded(uint256 amount, uint256 newBalance);
    event InternalPrincipalUDeducted(uint256 amount, uint256 newBalance);
    event InternalInterestUAdded(uint256 amount, uint256 newBalance);
    event InternalInterestUDeducted(uint256 amount, uint256 newBalance);
    event InternalUDeducted(uint256 amount, uint256 usedPrincipalU, uint256 usedInterestU);
    
    /// ===========================================
    /// 修饰器
    /// ===========================================
    
    /// @notice 业务调用权限：用户本人 或 授权合约
    modifier onlyUserOrAuthorized() {
        require(msg.sender == user || authorizedContracts[msg.sender], "UserWallet: not authorized");
        _;
    }
    
    /// ===========================================
    /// 初始化（替代构造函数）
    /// ===========================================
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }
    
    /**
     * @notice 初始化钱包
     * @param _owner 钱包所有者
     * @param _EPH EPH 代币地址
     * @param _LCV LCV 代币地址
     * @param _interactionContract 交互合约地址
     */
    function initialize(
        address _owner,
        address _user,
        address _EPH,
        address _LCV,
        address _interactionContract
    ) external initializer {
        require(_owner != address(0), "UserWallet: zero owner");
        require(_user != address(0), "UserWallet: zero user");
        require(_EPH != address(0), "UserWallet: zero EPH");
        require(_LCV != address(0), "UserWallet: zero LCV");
        require(_interactionContract != address(0), "UserWallet: zero interaction");

        __Ownable_init(_owner); // 升级/授权等管理权限由 owner（建议多签）掌控

        user = _user;
        EPH = _EPH;
        LCV = _LCV;
        interactionContract = _interactionContract;

        emit Initialized(_owner, _user, _EPH, _LCV, _interactionContract);
    }
    
    /// ===========================================
    /// 授权管理（动态）
    /// ===========================================
    
    /**
     * @notice 添加授权合约
     * @param contractAddress 合约地址
     */
    function addAuthorizedContract(address contractAddress) external onlyOwner 
    {
        require(contractAddress != address(0), "UserWallet: zero address");
        require(!authorizedContracts[contractAddress], "UserWallet: already authorized");
        
        authorizedContracts[contractAddress] = true;
        emit AuthorizedContractAdded(contractAddress);
    }
    
    /**
     * @notice 移除授权合约
     * @param contractAddress 合约地址
     */
    function removeAuthorizedContract(address contractAddress) external onlyOwner 
    {
        require(authorizedContracts[contractAddress], "UserWallet: not authorized");
        
        authorizedContracts[contractAddress] = false;
        emit AuthorizedContractRemoved(contractAddress);
    }
    
    /**
     * @notice 批量添加授权合约
     * @param contracts 合约地址数组
     */
    function batchAddAuthorizedContracts(address[] calldata contracts) external onlyOwner {
        for (uint256 i = 0; i < contracts.length; i++) {
            require(contracts[i] != address(0), "UserWallet: zero address");
            if (!authorizedContracts[contracts[i]]) {
                authorizedContracts[contracts[i]] = true;
                emit AuthorizedContractAdded(contracts[i]);
            }
        }
    }

    /// ===========================================
    /// 用户自助授权（✅ 方案2：体验更好）
    /// ===========================================

    /**
     * @notice 用户自己授权/取消授权“系统合约”（白名单由 InteractionContract.owner 管控）
     * @dev 目的：让用户在 useInternal=true 时，允许 BondCore 调用 deductInternalInterestU，而不需要系统 owner 逐个钱包配置。
     *
     * 安全性：
     * - 用户只能授权 InteractionContract.walletOperators==true 的合约（系统白名单）
     * - 用户只能操作“自己的钱包”（msg.sender==user）
     */
    function setAuthorizedSystemContract(address contractAddress, bool enabled) external {
        require(msg.sender == user, "UserWallet: only user");
        require(contractAddress != address(0), "UserWallet: zero address");
        require(
            IInteractionContractForWallet(interactionContract).walletOperators(contractAddress),
            "UserWallet: not system contract"
        );

        authorizedContracts[contractAddress] = enabled;
        emit UserAuthorizedSystemContractSet(user, contractAddress, enabled);
    }
    
    /// ===========================================
    /// EPH 资金操作
    /// ===========================================
    
    /**
     * @notice 存入 EPH
     * @param amount 存入数量
     */
    function depositEPH(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        
        IERC20(EPH).safeTransferFrom(msg.sender, address(this), amount);
        
        emit EPHDeposited(msg.sender, amount);
    }
    
    /**
     * @notice 提取 EPH
     * @param amount 提取数量
     * @param to 接收地址
     */
    function withdrawEPH(uint256 amount, address to) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        require(to != address(0), "UserWallet: zero to");
        require(balanceOfEPH() >= amount, "UserWallet: insufficient EPH");
        
        IERC20(EPH).safeTransfer(to, amount);
        
        emit EPHWithdrawn(to, amount);
    }
    
    /// ===========================================
    /// LCV 资金操作（含盈利税）
    /// ===========================================
    
    /**
     * @notice 存入 LCV
     * @param amount 存入数量
     * @param isDAPPSource 是否来自 DAPP 动态收益
     * @param costBasis 成本基础（USDT计价，18位小数）
     */
    /**
     * @notice 存入其他来源 LCV（用户自己买/别人转账/手动转入）
     * @dev 其他来源 = 100% 盈利来源（成本=0）
     */
    function depositOtherLCV(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        IERC20(LCV).safeTransferFrom(msg.sender, address(this), amount);
        otherSourceLCVBalance += amount;
        emit OtherLCVDeposited(msg.sender, amount);
    }

    /**
     * @notice 记录 DAPP 来源 LCV（由交互合约发奖后调用）
     * @param amount 发放数量（LCV，1e18）
     * @param priceU 发放时的实时价格（U/LCV，1e18）
     *
     * 记账规则（✅ 按你最新“均价=总花费/总数量”口径）：
     * - totalCostU += amount * priceU / 1e18
     * - dappAmount += amount
     */
    function recordDappLCV(uint256 amount, uint256 priceU) external {
        // 允许：
        // - InteractionContract 本体
        // - InteractionContract 当前设置的 rewardReceiver（比如 RewardDistributor）
        // - InteractionContract owner 配置的 rewardRecorders（方案B：ReferralReward / PerformanceReward / BombPool 等）
        if (msg.sender != interactionContract) {
            bool ok = (msg.sender == IInteractionContractForWallet(interactionContract).rewardReceiver())
                || IInteractionContractForWallet(interactionContract).rewardRecorders(msg.sender);
            require(ok, "UserWallet: only interaction/rewardReceiver/recorder");
        }
        require(amount > 0, "UserWallet: zero amount");
        require(priceU > 0, "UserWallet: zero price");

        dappSourceLCVBalance += amount;
        dappSourceTotalCostU += Math.mulDiv(amount, priceU, 1e18);

        emit DappLCVRecorded(amount, priceU, dappSourceLCVBalance, dappSourceTotalCostU);
    }

    /**
     * @notice 记录 Swap 购买的 LCV（由 LCVToken 在检测到买入时调用）
     * @param amount 购买数量（LCV，1e18）
     * @param priceU 购买时的实时价格（U/LCV，1e18）
     *
     * 记账规则（与 DAPP 来源相同，合并计算均价）：
     * - swapTotalCostU += amount * priceU / 1e18
     * - swapAmount += amount
     */
    function recordSwapLCV(uint256 amount, uint256 priceU) external {
        // 允许 LCV Token 或授权合约调用
        require(msg.sender == LCV || authorizedContracts[msg.sender], "UserWallet: only LCV token or authorized");
        require(amount > 0, "UserWallet: zero amount");
        require(priceU > 0, "UserWallet: zero price");

        swapSourceLCVBalance += amount;
        swapSourceTotalCostU += Math.mulDiv(amount, priceU, 1e18);

        emit SwapLCVRecorded(amount, priceU, swapSourceLCVBalance, swapSourceTotalCostU);
    }
    
    /**
     * @notice 卖出 LCV（✅ 按最新口径：先其他来源，不够再用合并来源(DAPP+Swap)）
     * @dev 本函数不直接对 pair 转账，而是：
     * 1) 将 sellAmount LCV 先转入 InteractionContract
     * 2) 调用 InteractionContract.executeSellForWallet(...) 在交互合约内手动扣 3% + 25%
     * 3) 交互合约把剩余转给 pair（swap 后续接 Router）
     */
    function sellLCV(uint256 sellAmount) external onlyUserOrAuthorized {
        require(sellAmount > 0, "UserWallet: zero sell");
        require(balanceOfLCV() >= sellAmount, "UserWallet: insufficient LCV");

        // 来源拆分（✅ 先其他来源，不够再用合并来源 DAPP + Swap）
        uint256 otherUsed = otherSourceLCVBalance < sellAmount ? otherSourceLCVBalance : sellAmount;
        uint256 combinedUsed = sellAmount - otherUsed;
        
        // 合并来源余额 = DAPP + Swap
        uint256 combinedBalance = dappSourceLCVBalance + swapSourceLCVBalance;
        require(combinedUsed <= combinedBalance, "UserWallet: insufficient combined LCV");

        // 把币转入交互合约，然后由交互合约执行"手动扣税+转pair"
        IERC20(LCV).safeTransfer(interactionContract, sellAmount);
        IInteractionContractForWallet(interactionContract).executeSellForWallet(user, sellAmount, otherUsed, combinedUsed);

        // 卖出成功后，更新来源余额
        otherSourceLCVBalance -= otherUsed;

        if (combinedUsed > 0) {
            // 按比例从 DAPP 和 Swap 来源扣减（按各自占比）
            // dappPart = combinedUsed * dappBalance / combinedBalance
            // swapPart = combinedUsed - dappPart
            uint256 dappPart = Math.mulDiv(combinedUsed, dappSourceLCVBalance, combinedBalance);
            uint256 swapPart = combinedUsed - dappPart;

            // 扣减 DAPP 来源
            if (dappPart > 0 && dappSourceLCVBalance > 0) {
                uint256 dappCostReduced = Math.mulDiv(dappSourceTotalCostU, dappPart, dappSourceLCVBalance);
                dappSourceLCVBalance -= dappPart;
                dappSourceTotalCostU -= dappCostReduced;
                if (dappSourceLCVBalance == 0) {
                    dappSourceTotalCostU = 0;
                }
            }

            // 扣减 Swap 来源
            if (swapPart > 0 && swapSourceLCVBalance > 0) {
                uint256 swapCostReduced = Math.mulDiv(swapSourceTotalCostU, swapPart, swapSourceLCVBalance);
                swapSourceLCVBalance -= swapPart;
                swapSourceTotalCostU -= swapCostReduced;
                if (swapSourceLCVBalance == 0) {
                    swapSourceTotalCostU = 0;
                }
            }
        }

        emit SoldLCV(sellAmount, otherUsed, combinedUsed);
    }
    
    /**
     * @notice 查询合并来源（DAPP + Swap）的均价（U/LCV，1e18）
     * @dev 合并余额为0时返回0
     */
    function getCombinedAvgCostU() external view returns (uint256) {
        uint256 combinedBalance = dappSourceLCVBalance + swapSourceLCVBalance;
        if (combinedBalance == 0) return 0;
        uint256 combinedCost = dappSourceTotalCostU + swapSourceTotalCostU;
        // avgCostU = totalCostU / amount（U/LCV）
        return Math.mulDiv(combinedCost, 1e18, combinedBalance);
    }

    /**
     * @notice 查询 DAPP 来源均价（U/LCV，1e18）- 保留向后兼容
     * @dev dapp余额为0时返回0
     */
    function getDappAvgCostU() external view returns (uint256) {
        if (dappSourceLCVBalance == 0) return 0;
        return Math.mulDiv(dappSourceTotalCostU, 1e18, dappSourceLCVBalance);
    }

    /**
     * @notice 查询 Swap 来源均价（U/LCV，1e18）
     * @dev swap余额为0时返回0
     */
    function getSwapAvgCostU() external view returns (uint256) {
        if (swapSourceLCVBalance == 0) return 0;
        return Math.mulDiv(swapSourceTotalCostU, 1e18, swapSourceLCVBalance);
    }
    
    /// ===========================================
    /// 内部 USDT 余额管理（纯记账）
    /// ===========================================
    
    /**
     * @notice 增加内部 USDT 余额
     * @param amount 增加数量（18位小数）
     */
    function addInternalInterestU(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");

        internalInterestU += amount;

        emit InternalInterestUAdded(amount, internalInterestU);
    }

    /// @notice 增加内部“本金 U”余额（18位小数）
    function addInternalPrincipalU(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        internalPrincipalU += amount;
        emit InternalPrincipalUAdded(amount, internalPrincipalU);
    }
    
    /**
     * @notice 扣除内部 USDT 余额
     * @param amount 扣除数量（18位小数）
     */
    function deductInternalInterestU(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        require(internalInterestU >= amount, "UserWallet: insufficient internal interest U");

        internalInterestU -= amount;

        emit InternalInterestUDeducted(amount, internalInterestU);
    }

    /// @notice 按顺序扣减内部余额（先本金，不够再利息）
    function deductInternalU(uint256 amount) external onlyUserOrAuthorized {
        require(amount > 0, "UserWallet: zero amount");
        uint256 p = internalPrincipalU;
        uint256 i = internalInterestU;
        require(p + i >= amount, "UserWallet: insufficient internal U");

        uint256 useP = p < amount ? p : amount;
        uint256 remain = amount - useP;
        uint256 useI = remain;

        if (useP > 0) {
            internalPrincipalU = p - useP;
            emit InternalPrincipalUDeducted(useP, internalPrincipalU);
        }
        if (useI > 0) {
            internalInterestU = i - useI;
            emit InternalInterestUDeducted(useI, internalInterestU);
        }

        emit InternalUDeducted(amount, useP, useI);
    }
    
    /// ===========================================
    /// 余额查询
    /// ===========================================
    
    /**
     * @notice 查询 EPH 余额
     */
    function balanceOfEPH() public view returns (uint256) {
        return IERC20(EPH).balanceOf(address(this));
    }
    
    /**
     * @notice 查询 LCV 总余额
     */
    function balanceOfLCV() public view returns (uint256) {
        return IERC20(LCV).balanceOf(address(this));
    }
    
    /**
     * @notice 查询 DAPP 来源的 LCV 余额
     */
    function balanceOfDAPPSourceLCV() external view returns (uint256) {
        return dappSourceLCVBalance;
    }
    
    /**
     * @notice 查询内部 USDT 余额
     */
    function getInternalInterestUBalance() external view returns (uint256) {
        return internalInterestU;
    }

    function getInternalPrincipalUBalance() external view returns (uint256) {
        return internalPrincipalU;
    }
    
    /// ===========================================
    /// UUPS 升级授权
    /// ===========================================
    
    /**
     * @notice 授权升级（仅 owner 可升级）
     */
    function _authorizeUpgrade(address /*newImplementation*/ ) internal override onlyOwner {}
    
    /// ===========================================
    /// 紧急提取（仅owner）
    /// ===========================================
    
    /**
     * @notice 紧急提取任意 ERC20 代币
     * @param token 代币地址
     * @param amount 数量
     * @param to 接收地址
     */
    function emergencyWithdraw(
        address token,
        uint256 amount,
        address to
    ) external onlyOwner {
        require(token != address(0), "UserWallet: zero token");
        require(to != address(0), "UserWallet: zero to");
        require(amount > 0, "UserWallet: zero amount");
        
        IERC20(token).safeTransfer(to, amount);
    }
}


