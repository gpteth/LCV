// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/token/ERC20/ERC20Upgradeable.sol";

interface INodeManager {
    function distributeRewards(uint256 bigAmount, uint256 smallAmount) external;
}

interface IUserWalletFactory {
    function isUserWallet(address wallet) external view returns (bool);
}

interface IPriceOracleForLCV {
    function getLCVPriceUSDT() external view returns (uint256);
}

interface IUserWalletRecordSwap {
    function recordSwapLCV(uint256 amount, uint256 priceU) external;
}

interface IInteractionRecordSwap {
    function recordDailyReinvestU(uint256 day, uint256 amountU) external;
}

/**
 * @title LCVToken
 * @notice LCV 代币 - 动态奖励代币，带交易税收机制
 * @dev 总供应 2100 万，初始分配：2000万到流动性池，100万到InteractionContract
 * 
 * 核心特性：
 * 1. 交易税收：买入3%、卖出3%
 * 2. 税收分配：大节点1.5%、小节点1.5%（买/卖），卖出不再包含 20% 销毁
 * 3. 交易开关：默认只能卖不能买
 * 4. 白名单：白名单用户可买入且无税收
 * 5. 盈利税：DAPP来源的LCV卖出时，盈利部分额外收25%税
 */
contract LCVToken is Initializable, ERC20Upgradeable, OwnableUpgradeable, UUPSUpgradeable {
    /// ===========================================
    /// 常量
    /// ===========================================
    
    /// @notice 代币总供应量：2100万
    uint256 public constant TOTAL_SUPPLY = 21_000_000 * 10**18;
    
    /// @notice 初始流动性分配：2000万（95.24%）
    uint256 public constant INITIAL_LIQUIDITY = 20_000_000 * 10**18;
    
    /// @notice 初始交互合约分配：100万（4.76%）
    uint256 public constant INITIAL_INTERACTION = 1_000_000 * 10**18;
    
    /// @notice 销毁地址（黑洞）
    address public constant BURN_ADDRESS = 0x000000000000000000000000000000000000dEaD;
    
    /// ===========================================
    /// 状态变量
    /// ===========================================
    
    /// @notice LCV-EPH Pancake v2 交易对地址
    address public pair;
    
    /// @notice 大节点税收接收地址
    address public bigNodeTaxReceiver;
    
    /// @notice 小节点税收接收地址
    address public smallNodeTaxReceiver;
    
    /// @notice 交互合约地址（接收盈利税）
    address public interactionContract;
    bool public interactionContractSet;

    /// @notice NodeManager（可选）：用于接收大/小节点税并分配到节点持有者
    /// @dev 为了保持向后兼容：不设置时，仍走 bigNodeTaxReceiver/smallNodeTaxReceiver
    address public nodeManager;

    /// @notice 是否自动把节点税回调到 NodeManager.distributeRewards（可选开启）
    /// @dev 开启后会在买/卖时尝试回调；用 try/catch 防止卡死交易
    bool public autoDistributeNodeTax;
    
    /// @notice 买入开关（默认关闭）
    bool public buyEnabled;
    
    /// @notice 卖出开关（默认开启）
    bool public sellEnabled;
    
    /// @notice 免税地址（不收交易税）
    mapping(address => bool) public taxExempt;

    /// @notice 白名单管理员：仅允许设置 taxExempt（免税/白名单）
    mapping(address => bool) public whitelistAdmins;

    /// @notice UserWalletFactory 地址（用于检测接收者是否是 UserWallet）
    address public userWalletFactory;

    /// @notice PriceOracle 地址（用于获取 LCV 实时价格）
    address public priceOracle;

    /// @notice 交易管理员：可以设置买入/卖出开关
    mapping(address => bool) public tradeAdmins;

    /// ===========================================
    /// 盈利税相关存储
    /// ===========================================
    
    /// @notice 用户从"其他来源"（外部转账）获得的 LCV 数量 - 视为 100% 盈利
    mapping(address => uint256) public otherSourceLCV;
    
    /// @notice 用户从 DAPP 获得的 LCV 数量（利息、奖励等）
    mapping(address => uint256) public dappSourceLCV;
    
    /// @notice 用户从 DAPP 获得 LCV 的总成本（USDT 计价，18位精度）
    mapping(address => uint256) public dappCostU;
    
    /// @notice DAPP 来源地址白名单（InteractionContract、BondCore 等）
    mapping(address => bool) public dappSourceAddresses;
    
    /// @notice 盈利税率：25%（2500 bps）
    uint256 public constant PROFIT_TAX_BPS = 2500;
    
    /// @notice 盈利税分配比例（基于盈利税总额的分配）
    /// 大节点 4% = 16% of 25%
    uint256 public constant PROFIT_TAX_BIG_NODE_RATIO = 1600;
    /// 小节点 6% = 24% of 25%  
    uint256 public constant PROFIT_TAX_SMALL_NODE_RATIO = 2400;
    /// 交互合约 10% = 40% of 25%
    uint256 public constant PROFIT_TAX_INTERACTION_RATIO = 4000;
    /// 销毁 5% = 20% of 25%
    uint256 public constant PROFIT_TAX_BURN_RATIO = 2000;
    
    /// @notice 是否启用盈利税
    bool public profitTaxEnabled;
    
    /// @notice 是否启用 SWAP 买入计入奖池
    bool public swapBuyContributeToPool;
    
    /// ===========================================
    /// 事件
    /// ===========================================
    
    event PairSet(address indexed pair);
    event TaxReceiversSet(address indexed bigNode, address indexed smallNode);
    event InteractionContractSet(address indexed interactionContract);
    event BuyEnabledSet(bool enabled);
    event SellEnabledSet(bool enabled);
    event TaxExemptSet(address indexed account, bool status);
    event WhitelistAdminSet(address indexed admin, bool enabled);
    event TaxCollected(address indexed from, address indexed to, uint256 amount, string taxType);
    event NodeManagerSet(address indexed oldNodeManager, address indexed newNodeManager);
    event AutoDistributeNodeTaxSet(bool enabled);
    event UserWalletFactorySet(address indexed factory);
    event PriceOracleSet(address indexed oracle);
    event SwapLCVRecordedForWallet(address indexed wallet, uint256 amount, uint256 priceU);
    event TradeAdminSet(address indexed admin, bool enabled);
    event SwapBuyContributeToPoolSet(bool enabled);
    event SwapBuyRecordedToPool(address indexed buyer, uint256 amountLCV, uint256 amountU, uint256 day);
    event DappSourceAddressSet(address indexed addr, bool enabled);
    event ProfitTaxEnabled(bool enabled);
    event ProfitTaxCollected(
        address indexed seller,
        uint256 profitU,
        uint256 taxLCV,
        uint256 toBigNode,
        uint256 toSmallNode,
        uint256 toInteraction,
        uint256 toBurn
    );
    event SourceRecordCorrected(address indexed user, uint256 amount, uint256 costU);
    event LCVSourceRecorded(address indexed user, uint256 amount, bool isDappSource, uint256 costU);
    
    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    /**
     * @notice 初始化 LCV（UUPS）
     * @dev 为了避免与 InteractionContract 产生“部署互相依赖”的循环，这里先不强制传 interactionContract。
     *      推荐部署顺序：先部署 LCVToken + InteractionContract，然后调用 setInteractionContract() 设置即可。
     * @param owner_ 合约 owner（升级/配置权限；建议多签）
     * @param liquidityReceiver 接收初始供应的地址（测试网建议用部署者，方便后续转币/加池）
     */
    function initialize(address owner_, address liquidityReceiver) external initializer {
        require(owner_ != address(0), "LCV: zero owner");
        require(liquidityReceiver != address(0), "LCV: zero address");
        __ERC20_init("LCV Token", "LCV");
        __Ownable_init(owner_);

        // 默认开关：只能卖不能买（与旧逻辑一致）
        buyEnabled = false;
        sellEnabled = true;

        // 铸造总供应（21m）给 liquidityReceiver
        _mint(liquidityReceiver, TOTAL_SUPPLY);

        // owner 免税（interactionContract 在 setInteractionContract 时再免税）
        taxExempt[owner_] = true;

        // owner 默认也是白名单管理员（可再添加其他管理员）
        whitelistAdmins[owner_] = true;
    }
    modifier onlyWhitelistAdmin() {
        require(msg.sender == owner() || whitelistAdmins[msg.sender], "LCV: not whitelist admin");
        _;
    }

    modifier onlyTradeAdmin() {
        require(msg.sender == owner() || tradeAdmins[msg.sender], "LCV: not trade admin");
        _;
    }

    /// @notice 设置白名单管理员（仅 owner）
    function setWhitelistAdmin(address admin, bool enabled) external onlyOwner {
        require(admin != address(0), "LCV: zero address");
        whitelistAdmins[admin] = enabled;
        emit WhitelistAdminSet(admin, enabled);
    }

    /// @notice 设置交易管理员（可以设置买入/卖出开关）
    function setTradeAdmin(address admin, bool enabled) external onlyOwner {
        require(admin != address(0), "LCV: zero address");
        tradeAdmins[admin] = enabled;
        emit TradeAdminSet(admin, enabled);
    }


    /// @notice 设置交互合约地址（接收盈利税等）
    /// @dev 允许设置一次；设置后自动把交互合约加入免税白名单
    function setInteractionContract(address _interactionContract) external onlyOwner {
        require(_interactionContract != address(0), "LCV: zero interaction");
        require(!interactionContractSet, "LCV: interaction already set");
        interactionContract = _interactionContract;
        interactionContractSet = true;
        taxExempt[_interactionContract] = true;
        emit InteractionContractSet(_interactionContract);
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}
    
    /// ===========================================
    /// 管理员函数
    /// ===========================================
    
    /**
     * @notice 设置 LCV-EPH 交易对地址
     * @param _pair Pancake v2 交易对地址
     */
    function setPair(address _pair) external onlyOwner {
        require(_pair != address(0), "LCV: zero address");
        require(pair == address(0), "LCV: pair already set");
        pair = _pair;
        emit PairSet(_pair);
    }
    
    /**
     * @notice 设置税收接收地址
     * @param _bigNodeTaxReceiver 大节点税收接收地址（NodeManager）
     * @param _smallNodeTaxReceiver 小节点税收接收地址（NodeManager）
     */
    function setTaxReceivers(
        address _bigNodeTaxReceiver,
        address _smallNodeTaxReceiver
    ) external onlyOwner {
        require(_bigNodeTaxReceiver != address(0), "LCV: zero address");
        require(_smallNodeTaxReceiver != address(0), "LCV: zero address");
        
        bigNodeTaxReceiver = _bigNodeTaxReceiver;
        smallNodeTaxReceiver = _smallNodeTaxReceiver;
        
        // 税收接收地址免税
        taxExempt[_bigNodeTaxReceiver] = true;
        taxExempt[_smallNodeTaxReceiver] = true;
        
        emit TaxReceiversSet(_bigNodeTaxReceiver, _smallNodeTaxReceiver);
    }
    
    /**
     * @notice 设置买入开关
     * @param enabled true=允许买入，false=禁止买入
     * @dev 交易管理员或 Owner 可调用
     */
    function setBuyEnabled(bool enabled) external onlyTradeAdmin {
        buyEnabled = enabled;
        emit BuyEnabledSet(enabled);
    }
    
    /**
     * @notice 设置卖出开关
     * @param enabled true=允许卖出，false=禁止卖出
     * @dev 交易管理员或 Owner 可调用
     */
    function setSellEnabled(bool enabled) external onlyTradeAdmin {
        sellEnabled = enabled;
        emit SellEnabledSet(enabled);
    }
    
    /**
     * @notice 设置免税地址（不收交易税）
     * @param account 地址
     * @param status true=免税，false=不免税
     */
    function setTaxExempt(address account, bool status) external onlyWhitelistAdmin {
        require(account != address(0), "LCV: zero address");
        taxExempt[account] = status;
        emit TaxExemptSet(account, status);
    }

    /**
     * @notice 设置 NodeManager（用于接收节点税）
     * @dev 不会影响已有的 big/small tax receiver 配置；仅当 nodeManager != 0 时启用“节点税转入 NodeManager”
     */
    function setNodeManager(address _nodeManager) external onlyOwner {
        require(_nodeManager != address(0), "LCV: zero address");
        address old = nodeManager;
        nodeManager = _nodeManager;

        // NodeManager 作为系统合约，建议免税（避免未来被误判买卖逻辑）
        taxExempt[_nodeManager] = true;

        emit NodeManagerSet(old, _nodeManager);
    }

    /**
     * @notice 是否自动回调 NodeManager.distributeRewards
     * @dev 用 try/catch 防止上游交易因分配失败而回滚
     */
    function setAutoDistributeNodeTax(bool enabled) external onlyOwner {
        autoDistributeNodeTax = enabled;
        emit AutoDistributeNodeTaxSet(enabled);
    }

    /**
     * @notice 设置 UserWalletFactory（用于检测买入接收者是否是 UserWallet）
     */
    function setUserWalletFactory(address _factory) external onlyOwner {
        userWalletFactory = _factory;
        emit UserWalletFactorySet(_factory);
    }

    /**
     * @notice 设置 PriceOracle（用于获取 LCV 实时价格，记录 Swap 购买成本）
     */
    function setPriceOracle(address _oracle) external onlyOwner {
        priceOracle = _oracle;
        emit PriceOracleSet(_oracle);
    }

    /**
     * @notice 设置 DAPP 来源地址（这些地址转出的 LCV 记录为 DAPP 来源）
     * @param addr DAPP 合约地址（如 InteractionContract、BondCore）
     * @param enabled 是否启用
     */
    function setDappSourceAddress(address addr, bool enabled) external onlyOwner {
        require(addr != address(0), "LCV: zero address");
        dappSourceAddresses[addr] = enabled;
        emit DappSourceAddressSet(addr, enabled);
    }

    /**
     * @notice 启用/禁用盈利税
     */
    function setProfitTaxEnabled(bool enabled) external onlyOwner {
        profitTaxEnabled = enabled;
        emit ProfitTaxEnabled(enabled);
    }
    
    /**
     * @notice 设置 SWAP 买入是否计入每日奖励池
     * @param enabled 是否启用
     */
    function setSwapBuyContributeToPool(bool enabled) external onlyOwner {
        swapBuyContributeToPool = enabled;
        emit SwapBuyContributeToPoolSet(enabled);
    }

    /**
     * @notice 管理员修正用户的 LCV 来源记录
     * @dev 用于修复旧版本合约中未正确记录成本的 LCV
     *      将 otherSourceLCV 转换为 dappSourceLCV，并设置正确的成本
     * @param user 用户地址
     * @param amount 要修正的 LCV 数量（18位精度）
     * @param costU 这些 LCV 的成本（USDT，18位精度）
     */
    function correctSourceRecord(
        address user,
        uint256 amount,
        uint256 costU
    ) external onlyOwner {
        require(user != address(0), "LCV: zero address");
        require(amount > 0, "LCV: zero amount");
        
        // 确保用户有足够的 otherSourceLCV
        uint256 otherBalance = otherSourceLCV[user];
        require(otherBalance >= amount, "LCV: insufficient otherSource balance");
        
        // 从 otherSource 减少
        otherSourceLCV[user] = otherBalance - amount;
        
        // 添加到 dappSource
        dappSourceLCV[user] += amount;
        dappCostU[user] += costU;
        
        emit SourceRecordCorrected(user, amount, costU);
    }

    /**
     * @notice 批量修正用户的 LCV 来源记录
     * @param users 用户地址数组
     * @param amounts LCV 数量数组
     * @param costs 成本数组（USDT）
     */
    function batchCorrectSourceRecord(
        address[] calldata users,
        uint256[] calldata amounts,
        uint256[] calldata costs
    ) external onlyOwner {
        require(users.length == amounts.length && amounts.length == costs.length, "LCV: length mismatch");
        
        for (uint256 i = 0; i < users.length; i++) {
            address user = users[i];
            uint256 amount = amounts[i];
            uint256 costU = costs[i];
            
            if (user == address(0) || amount == 0) continue;
            
            uint256 otherBalance = otherSourceLCV[user];
            if (otherBalance < amount) continue;
            
            otherSourceLCV[user] = otherBalance - amount;
            dappSourceLCV[user] += amount;
            dappCostU[user] += costU;
            
            emit SourceRecordCorrected(user, amount, costU);
        }
    }

    function _tryDistributeNodeTax(uint256 bigAmount, uint256 smallAmount) internal {
        if (!autoDistributeNodeTax) return;
        address nm = nodeManager;
        if (nm == address(0)) return;

        // ✅ 绝不因为分配失败而卡死交易：失败就吞掉，节点税仍然留在 NodeManager 里
        INodeManager(nm).distributeRewards(bigAmount, smallAmount);
    }

    /**
     * @notice 尝试记录 Swap 购买的 LCV 到 UserWallet
     * @dev 如果接收者是 UserWallet，则调用 recordSwapLCV 记录购买成本
     *      失败不会阻断交易
     */
    function _tryRecordSwapLCVForWallet(address to, uint256 amount) internal {
        // 必须配置 UserWalletFactory 和 PriceOracle
        address factory = userWalletFactory;
        address oracle = priceOracle;
        if (factory == address(0) || oracle == address(0)) return;

        // 检查接收者是否是 UserWallet
        bool isWallet = IUserWalletFactory(factory).isUserWallet(to);
        if (!isWallet) return;

        // 获取当前 LCV 价格
        uint256 priceU = IPriceOracleForLCV(oracle).getLCVPriceUSDT();
        if (priceU == 0) return;

        // 记录到 UserWallet
        IUserWalletRecordSwap(to).recordSwapLCV(amount, priceU);
        emit SwapLCVRecordedForWallet(to, amount, priceU);
    }
    
    /**
     * @notice 尝试记录 SWAP 买入到每日奖励池
     * @dev 如果启用了 swapBuyContributeToPool，则将买入金额（U 价值）记录到 InteractionContract
     *      失败不会阻断交易
     * @param buyer 买入者地址
     * @param amountLCV 买入的 LCV 数量
     * @param amountU 买入的 U 价值（已计算好）
     */
    function _tryRecordSwapBuyToPool(address buyer, uint256 amountLCV, uint256 amountU) internal {
        // 检查开关
        if (!swapBuyContributeToPool) return;
        
        // 检查配置
        address ic = interactionContract;
        if (ic == address(0)) return;
        if (amountU == 0) return;
        
        // 计算当前日
        // ✅ 使用 600 秒作为测试网的 daySeconds（与合约配置一致）
        uint256 daySeconds = 600; // 测试网：10分钟 = 1天
        uint256 day = block.timestamp / daySeconds;
        
        // 记录到 InteractionContract
        IInteractionRecordSwap(ic).recordDailyReinvestU(day, amountU);
        emit SwapBuyRecordedToPool(buyer, amountLCV, amountU, day);
    }
    
    /// ===========================================
    /// 核心转账逻辑（带税收）
    /// ===========================================
    
    /**
     * @notice 重写 transfer 函数，加入税收逻辑
     */
    function _update(
        address from,
        address to,
        uint256 amount
    ) internal virtual override {
        // 铸造不收税，但要追踪来源
        if (from == address(0)) {
            super._update(from, to, amount);
            // 铸造的币视为其他来源（100%盈利）
            _recordOtherSource(to, amount);
            return;
        }
        
        // 销毁不收税
        if (to == address(0) || to == BURN_ADDRESS) {
            // 消耗来源记录
            _consumeSource(from, amount);
            super._update(from, to, amount);
            return;
        }
        
        // 免税地址不收税（买/卖/转账均免税；同时也会绕过 buyEnabled 检查）
        if (taxExempt[from] || taxExempt[to]) {
            // 追踪来源：从 DAPP 地址转出 = DAPP 来源
            _transferSource(from, to, amount);
            super._update(from, to, amount);
            
            // ⭐ 即使免税，SWAP 买入也计入每日奖励池
            bool isBuyExempt = from == pair;
            if (isBuyExempt && swapBuyContributeToPool) {
                uint256 buyCostU = 0;
                if (priceOracle != address(0)) {
                    uint256 priceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
                    buyCostU = (amount * priceU) / 1e18;
                }
                _tryRecordSwapBuyToPool(to, amount, buyCostU);
            }
            return;
        }
        
        // 检查是否是交易对交易
        bool isBuy = from == pair;   // 从交易对买入
        bool isSell = to == pair;     // 卖给交易对
        
        // 非交易对交易（普通转账）不收税，但追踪来源
        if (!isBuy && !isSell) {
            _transferSource(from, to, amount);
            super._update(from, to, amount);
            return;
        }
        
        // === 买入逻辑 ===
        if (isBuy) {
            // 非白名单检查买入开关
            require(buyEnabled, "LCV: buy not enabled");
            
            // 买入税：3%
            uint256 taxAmount = amount * 3 / 100;
            uint256 netAmount = amount - taxAmount;
            
            // 分配税收：大节点 1.5%，小节点 1.5%
            uint256 bigNodeTax = taxAmount / 2;
            uint256 smallNodeTax = taxAmount - bigNodeTax;

            // 节点税：优先转入 NodeManager（若已配置）；否则走旧的 big/small receiver
            address nm = nodeManager;
            if (nm != address(0)) {
                super._update(from, nm, bigNodeTax);
                super._update(from, nm, smallNodeTax);
                _tryDistributeNodeTax(bigNodeTax, smallNodeTax);

                emit TaxCollected(from, nm, bigNodeTax, "BuyTax-BigNode");
                emit TaxCollected(from, nm, smallNodeTax, "BuyTax-SmallNode");
            } else {
                super._update(from, bigNodeTaxReceiver, bigNodeTax);
                super._update(from, smallNodeTaxReceiver, smallNodeTax);

                emit TaxCollected(from, bigNodeTaxReceiver, bigNodeTax, "BuyTax-BigNode");
                emit TaxCollected(from, smallNodeTaxReceiver, smallNodeTax, "BuyTax-SmallNode");
            }
            super._update(from, to, netAmount);

            // ✅ 修复：买入的 LCV 记录为 DAPP 来源（有成本），按实际购买价格计算成本
            // 这样卖出时只对盈利部分（卖出价 - 买入价）收 25% 税
            uint256 buyCostU = 0;
            if (priceOracle != address(0)) {
                uint256 priceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
                buyCostU = (netAmount * priceU) / 1e18;
            }
            _recordDappSource(to, netAmount, buyCostU);

            // ⭐ 如果接收者是 UserWallet，记录 Swap 购买的 LCV
            _tryRecordSwapLCVForWallet(to, netAmount);
            
            // ⭐ SWAP 买入计入每日奖励池（如果启用）
            _tryRecordSwapBuyToPool(to, netAmount, buyCostU);
            return;
        }
        
        // === 卖出逻辑 ===
        if (isSell) {
            require(sellEnabled, "LCV: sell not enabled");
            
            // 1. 计算滑点（3%）：大节点1.5% + 小节点1.5%
            uint256 totalSlippage = amount * 30 / 1000;  // 3%
            uint256 bigNodeTax = totalSlippage / 2;       // 1.5%
            uint256 smallNodeTax = totalSlippage - bigNodeTax; // 1.5%
            
            // 2. ✅ 滑点优先从 otherSource 扣除
            // 如果 otherSource 不够，剩余滑点从 dappSource 扣
            uint256 otherBalance = otherSourceLCV[from];
            uint256 dappBalance = dappSourceLCV[from];
            
            uint256 slippageFromOther = 0;
            uint256 slippageFromDapp = 0;
            
            if (otherBalance >= totalSlippage) {
                // otherSource 足够扣滑点
                slippageFromOther = totalSlippage;
            } else {
                // otherSource 不够，剩余从 dappSource 扣
                slippageFromOther = otherBalance;
                slippageFromDapp = totalSlippage - otherBalance;
            }
            
            // 3. 计算扣除滑点后，各来源还剩多少可卖
            uint256 otherToSell = 0;
            uint256 dappToSell = 0;
            uint256 sellRemaining = amount - totalSlippage;  // 实际参与卖出的数量
            
            // 先从 otherSource 卖
            uint256 otherAfterSlippage = otherBalance - slippageFromOther;
            if (sellRemaining > 0 && otherAfterSlippage > 0) {
                otherToSell = sellRemaining > otherAfterSlippage ? otherAfterSlippage : sellRemaining;
                sellRemaining -= otherToSell;
            }
            
            // 再从 dappSource 卖
            uint256 dappAfterSlippage = dappBalance - slippageFromDapp;
            if (sellRemaining > 0 && dappAfterSlippage > 0) {
                dappToSell = sellRemaining > dappAfterSlippage ? dappAfterSlippage : sellRemaining;
            }
            
            // 4. 计算盈利税（基于扣滑点后的各来源卖出数量）
            uint256 profitTaxLCV = 0;
            if (profitTaxEnabled) {
                profitTaxLCV = _calculateProfitTaxWithSources(from, otherToSell, dappToSell);
            }
            
            // 5. 消耗来源记录
            _consumeSource(from, amount);
            
            // 6. 最终净额
            uint256 netAmount = amount - totalSlippage - profitTaxLCV;

            // 7. 节点税转账
            address nm = nodeManager;
            if (nm != address(0)) {
                super._update(from, nm, bigNodeTax);
                super._update(from, nm, smallNodeTax);
                _tryDistributeNodeTax(bigNodeTax, smallNodeTax);

                emit TaxCollected(from, nm, bigNodeTax, "SellTax-BigNode");
                emit TaxCollected(from, nm, smallNodeTax, "SellTax-SmallNode");
            } else {
                super._update(from, bigNodeTaxReceiver, bigNodeTax);
                super._update(from, smallNodeTaxReceiver, smallNodeTax);

                emit TaxCollected(from, bigNodeTaxReceiver, bigNodeTax, "SellTax-BigNode");
                emit TaxCollected(from, smallNodeTaxReceiver, smallNodeTax, "SellTax-SmallNode");
            }
            super._update(from, to, netAmount);
            
            return;
        }
    }

    /// ===========================================
    /// 盈利税内部函数
    /// ===========================================

    /**
     * @notice 记录"其他来源" LCV（外部转账、购买、铸造）
     */
    function _recordOtherSource(address user, uint256 amount) internal {
        if (user == address(0) || amount == 0) return;
        otherSourceLCV[user] += amount;
        emit LCVSourceRecorded(user, amount, false, 0);
    }

    /**
     * @notice 记录"DAPP 来源" LCV（利息、奖励等）
     * @param user 接收者
     * @param amount LCV 数量
     * @param costU 这批 LCV 的成本（USDT 计价）
     */
    function _recordDappSource(address user, uint256 amount, uint256 costU) internal {
        if (user == address(0) || amount == 0) return;
        dappSourceLCV[user] += amount;
        dappCostU[user] += costU;
        emit LCVSourceRecorded(user, amount, true, costU);
    }

    /**
     * @notice 转账时转移来源记录
     */
    function _transferSource(address from, address to, uint256 amount) internal {
        if (from == address(0) || to == address(0) || amount == 0) return;

        // 判断发送方是否是 DAPP 来源地址
        bool isDappSource = dappSourceAddresses[from];

        if (isDappSource) {
            // 从 DAPP 地址转出 → 接收方记为 DAPP 来源
            // 获取当前 LCV 价格作为成本
            uint256 costU = 0;
            if (priceOracle != address(0)) {
                uint256 priceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
                costU = (amount * priceU) / 1e18;
            }
            _recordDappSource(to, amount, costU);
        } else {
            // 普通转账 → 接收方记为"其他来源"（100% 盈利）
            _recordOtherSource(to, amount);
        }

        // 消耗发送方的来源记录
        _consumeSource(from, amount);
    }

    /**
     * @notice 消耗用户的 LCV 来源记录（卖出/转出/销毁时调用）
     * @dev 优先消耗"其他来源"，再消耗"DAPP 来源"
     */
    function _consumeSource(address user, uint256 amount) internal {
        if (user == address(0) || amount == 0) return;

        uint256 remaining = amount;

        // 1. 优先消耗"其他来源"
        uint256 otherBalance = otherSourceLCV[user];
        if (otherBalance > 0) {
            uint256 consumeOther = remaining > otherBalance ? otherBalance : remaining;
            otherSourceLCV[user] -= consumeOther;
            remaining -= consumeOther;
        }

        // 2. 再消耗"DAPP 来源"
        if (remaining > 0) {
            uint256 dappBalance = dappSourceLCV[user];
            if (dappBalance > 0) {
                uint256 consumeDapp = remaining > dappBalance ? dappBalance : remaining;
                
                // 按比例扣减成本
                uint256 costToRemove = 0;
                if (dappBalance > 0 && dappCostU[user] > 0) {
                    costToRemove = (dappCostU[user] * consumeDapp) / dappBalance;
                }
                
                dappSourceLCV[user] -= consumeDapp;
                dappCostU[user] = dappCostU[user] > costToRemove ? dappCostU[user] - costToRemove : 0;
                remaining -= consumeDapp;
            }
        }
        // 如果 remaining > 0，说明用户持有的 LCV 多于记录（可能是旧数据），忽略
    }

    /**
     * @notice 计算并收取盈利税
     * @param seller 卖出者
     * @param sellAmount 卖出的 LCV 数量
     * @return profitTaxLCV 盈利税（LCV 数量）
     */
    function _calculateAndCollectProfitTax(address seller, uint256 sellAmount) internal returns (uint256 profitTaxLCV) {
        // 获取当前 LCV 价格
        if (priceOracle == address(0)) return 0;
        
        uint256 currentPriceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
        if (currentPriceU == 0) return 0;

        uint256 remaining = sellAmount;
        uint256 totalProfitU = 0;

        // 1. 先卖"其他来源"（100% 盈利）
        uint256 otherBalance = otherSourceLCV[seller];
        if (remaining > 0 && otherBalance > 0) {
            uint256 sellOther = remaining > otherBalance ? otherBalance : remaining;
            // 100% 盈利
            uint256 profitFromOther = (sellOther * currentPriceU) / 1e18;
            totalProfitU += profitFromOther;
            remaining -= sellOther;
        }

        // 2. 再卖"DAPP 来源"（按均价计算盈利）
        uint256 dappBalance = dappSourceLCV[seller];
        if (remaining > 0 && dappBalance > 0) {
            uint256 sellDapp = remaining > dappBalance ? dappBalance : remaining;
            
            // 计算这部分的成本
            uint256 avgCostPerLCV = dappBalance > 0 ? (dappCostU[seller] * 1e18) / dappBalance : 0;
            uint256 costForSellDapp = (sellDapp * avgCostPerLCV) / 1e18;
            uint256 valueForSellDapp = (sellDapp * currentPriceU) / 1e18;
            
            // 盈利 = 卖出价值 - 成本（只计算正盈利）
            if (valueForSellDapp > costForSellDapp) {
                totalProfitU += (valueForSellDapp - costForSellDapp);
            }
        }

        // 如果没有盈利，不收税
        if (totalProfitU == 0) return 0;

        // 计算盈利税（盈利的 25%，转换为 LCV）
        uint256 profitTaxU = (totalProfitU * PROFIT_TAX_BPS) / 10000;
        profitTaxLCV = (profitTaxU * 1e18) / currentPriceU;

        // 确保不超过卖出数量
        if (profitTaxLCV > sellAmount) {
            profitTaxLCV = sellAmount / 4; // 最多扣 25%
        }

        if (profitTaxLCV == 0) return 0;

        // 分配盈利税
        _distributeProfitTax(seller, profitTaxLCV, totalProfitU);

        return profitTaxLCV;
    }
    
    /**
     * @notice 基于已分配的来源数量计算盈利税
     * @dev 滑点优先从 otherSource 扣除后调用此函数
     * @param seller 卖出者
     * @param otherToSell 从 otherSource 卖出的数量（扣滑点后）
     * @param dappToSell 从 dappSource 卖出的数量（扣滑点后）
     * @return profitTaxLCV 盈利税（LCV 数量）
     */
    function _calculateProfitTaxWithSources(address seller, uint256 otherToSell, uint256 dappToSell) 
        internal 
        returns (uint256 profitTaxLCV) 
    {
        // 获取当前 LCV 价格
        if (priceOracle == address(0)) return 0;
        
        uint256 currentPriceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
        if (currentPriceU == 0) return 0;

        uint256 totalProfitU = 0;

        // 1. otherSource 部分（100% 盈利）
        if (otherToSell > 0) {
            uint256 profitFromOther = (otherToSell * currentPriceU) / 1e18;
            totalProfitU += profitFromOther;
        }

        // 2. dappSource 部分（按均价计算盈利）
        if (dappToSell > 0) {
            uint256 dappBalance = dappSourceLCV[seller];
            if (dappBalance > 0) {
                // 计算这部分的成本
                uint256 avgCostPerLCV = (dappCostU[seller] * 1e18) / dappBalance;
                uint256 costForSellDapp = (dappToSell * avgCostPerLCV) / 1e18;
                uint256 valueForSellDapp = (dappToSell * currentPriceU) / 1e18;
                
                // 盈利 = 卖出价值 - 成本（只计算正盈利）
                if (valueForSellDapp > costForSellDapp) {
                    totalProfitU += (valueForSellDapp - costForSellDapp);
                }
            }
        }

        // 如果没有盈利，不收税
        if (totalProfitU == 0) return 0;

        // 计算盈利税（盈利的 25%，转换为 LCV）
        uint256 profitTaxU = (totalProfitU * PROFIT_TAX_BPS) / 10000;
        profitTaxLCV = (profitTaxU * 1e18) / currentPriceU;

        // 确保不超过卖出数量
        uint256 totalSell = otherToSell + dappToSell;
        if (profitTaxLCV > totalSell) {
            profitTaxLCV = totalSell / 4; // 最多扣 25%
        }

        if (profitTaxLCV == 0) return 0;

        // 分配盈利税
        _distributeProfitTax(seller, profitTaxLCV, totalProfitU);

        return profitTaxLCV;
    }

    /**
     * @notice 分配盈利税
     * @param seller 卖出者
     * @param taxLCV 盈利税 LCV 数量
     * @param profitU 盈利金额（USDT）
     */
    function _distributeProfitTax(address seller, uint256 taxLCV, uint256 profitU) internal {
        // 分配比例（基于税收总额）：
        // 大节点 16% (4% of profit)
        // 小节点 24% (6% of profit)
        // 交互合约 40% (10% of profit)
        // 销毁 20% (5% of profit)
        
        uint256 toBigNode = (taxLCV * PROFIT_TAX_BIG_NODE_RATIO) / 10000;
        uint256 toSmallNode = (taxLCV * PROFIT_TAX_SMALL_NODE_RATIO) / 10000;
        uint256 toInteraction = (taxLCV * PROFIT_TAX_INTERACTION_RATIO) / 10000;
        uint256 toBurn = taxLCV - toBigNode - toSmallNode - toInteraction; // 剩余全销毁

        // 转账
        address nm = nodeManager;
        if (nm != address(0)) {
            if (toBigNode > 0) super._update(seller, nm, toBigNode);
            if (toSmallNode > 0) super._update(seller, nm, toSmallNode);
            _tryDistributeNodeTax(toBigNode, toSmallNode);
        } else {
            if (toBigNode > 0 && bigNodeTaxReceiver != address(0)) {
                super._update(seller, bigNodeTaxReceiver, toBigNode);
            }
            if (toSmallNode > 0 && smallNodeTaxReceiver != address(0)) {
                super._update(seller, smallNodeTaxReceiver, toSmallNode);
            }
        }

        if (toInteraction > 0 && interactionContract != address(0)) {
            super._update(seller, interactionContract, toInteraction);
        }

        if (toBurn > 0) {
            super._update(seller, BURN_ADDRESS, toBurn);
        }

        emit ProfitTaxCollected(seller, profitU, taxLCV, toBigNode, toSmallNode, toInteraction, toBurn);
    }
    
    /// ===========================================
    /// 查询函数
    /// ===========================================
    
    /**
     * @notice 查询实际销毁数量（发送到黑洞的总量）
     */
    function totalBurned() external view returns (uint256) {
        return balanceOf(BURN_ADDRESS);
    }
    
    /**
     * @notice 查询实际流通量（总供应 - 已销毁）
     */
    function circulatingSupply() external view returns (uint256) {
        return TOTAL_SUPPLY - balanceOf(BURN_ADDRESS);
    }

    /**
     * @notice 查询用户 LCV 来源详情
     * @param user 用户地址
     * @return otherLCV 其他来源 LCV（100%盈利）
     * @return dappLCV DAPP 来源 LCV
     * @return dappCost DAPP 来源的总成本（USDT）
     */
    function getUserLCVSource(address user) external view returns (
        uint256 otherLCV,
        uint256 dappLCV,
        uint256 dappCost
    ) {
        return (otherSourceLCV[user], dappSourceLCV[user], dappCostU[user]);
    }

    /**
     * @notice 预估卖出时的盈利税
     * @dev 计算顺序：先扣滑点 3%，剩余部分再计算盈利税
     * @param seller 卖出者
     * @param sellAmount 卖出数量
     * @return estimatedTaxLCV 预估盈利税（LCV）
     * @return estimatedProfitU 预估盈利（USDT）
     */
    function estimateProfitTax(address seller, uint256 sellAmount) external view returns (
        uint256 estimatedTaxLCV,
        uint256 estimatedProfitU
    ) {
        if (!profitTaxEnabled || priceOracle == address(0)) return (0, 0);

        uint256 currentPriceU = IPriceOracleForLCV(priceOracle).getLCVPriceUSDT();
        if (currentPriceU == 0) return (0, 0);

        // 先扣滑点 3%（大节点1.5% + 小节点1.5%）
        uint256 slippage = sellAmount * 30 / 1000; // 3%
        uint256 amountAfterSlippage = sellAmount - slippage;
        
        uint256 remaining = amountAfterSlippage;
        uint256 totalProfitU = 0;

        // 1. 先卖"其他来源"（100% 盈利）
        uint256 otherBalance = otherSourceLCV[seller];
        if (remaining > 0 && otherBalance > 0) {
            uint256 sellOther = remaining > otherBalance ? otherBalance : remaining;
            totalProfitU += (sellOther * currentPriceU) / 1e18;
            remaining -= sellOther;
        }

        // 2. 再卖"DAPP 来源"
        uint256 dappBalance = dappSourceLCV[seller];
        if (remaining > 0 && dappBalance > 0) {
            uint256 sellDapp = remaining > dappBalance ? dappBalance : remaining;
            uint256 avgCostPerLCV = dappBalance > 0 ? (dappCostU[seller] * 1e18) / dappBalance : 0;
            uint256 costForSellDapp = (sellDapp * avgCostPerLCV) / 1e18;
            uint256 valueForSellDapp = (sellDapp * currentPriceU) / 1e18;
            
            if (valueForSellDapp > costForSellDapp) {
                totalProfitU += (valueForSellDapp - costForSellDapp);
            }
        }

        if (totalProfitU == 0) return (0, 0);

        uint256 profitTaxU = (totalProfitU * PROFIT_TAX_BPS) / 10000;
        estimatedTaxLCV = (profitTaxU * 1e18) / currentPriceU;
        
        // 盈利税不能超过滑点后剩余数量的 25%
        if (estimatedTaxLCV > amountAfterSlippage) {
            estimatedTaxLCV = amountAfterSlippage / 4;
        }

        return (estimatedTaxLCV, totalProfitU);
    }

    uint256[44] private __gap; // 减少 gap 数量以适应新增存储
}

