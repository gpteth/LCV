// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "@openzeppelin-upgradeable/contracts/proxy/utils/Initializable.sol";
import "@openzeppelin-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";
import "@openzeppelin-upgradeable/contracts/access/OwnableUpgradeable.sol";
import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";

import {AccountManager} from "../account/AccountManager.sol";

interface INodeManagerPurchase {
    function recordPurchase(address user, uint8 nodeType, uint256 shares) external;
}

/// @notice 最小 Router 接口（参考旧工程 IRouter）
interface IRouterLike {
    function WETH() external view returns (address);
    function getAmountsOut(uint256 amountIn, address[] calldata path) external view returns (uint256[] memory amounts);
    function swapExactTokensForTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external returns (uint256[] memory amounts);
}

/// @notice 与旧工程 BuyNode / ThreeBuyNode 同名结构（仅用于 order 记录）
struct Order {
    uint256 orderNo;
    address token;
    address from;
    address to;
    uint256 amount; // 份数
    uint256 price; // 单价
    uint256 nodeType; // 1:starNode,2:galaxyNode
    uint256 blockNumber;
    uint256 timestamp;
}

/**
 * @title BuyNode
 * @notice 节点购买入口（链上购买）
 *
 * 参考旧工程：`lcv_contract-master-contract-src/contract/src/BuyNode.sol`
 * - 保留 “buyNode(nodeType, amount)” 的交互形态（nodeType=1/2）
 * - 你确认选择 1B：继续采用旧工程风格 “USDT + Router 兑换 + vaults 轮询收款”
 * - 本合约负责：收款/兑换/落库 order + 调用 NodeManager 记录份数（用户↔节点对应关系）
 *
 * 设计目标（MVP）：
 * - 只负责：收款(EPH) + 触发 NodeManager 记录份数
 * - 不负责：税收分配、奖励提取（这些都在 NodeManager）
 */
contract BuyNode is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;

    // 旧合约 nodeType：1=starNode, 2=galaxyNode
    uint8 internal constant STAR = 1;
    uint8 internal constant GALAXY = 2;

    IERC20 public USDT;
    AccountManager public accountManager;
    address public nodeManager;

    mapping(uint256 => Order) private orders;
    address[] public vaults;

    /// @notice 旧工程兼容：可给若干 op 授权（本工程当前逻辑不强依赖，但保留以兼容旧前端/后端）
    mapping(address => bool) public ops;
    uint256 public orderId;

    uint256 public starNodePrice = 1000e18;
    uint256 public galaxyNodePrice = 5000e18;

    /// @notice v2 router（Pancake v2 风格）
    address public router;

    /// @notice 旧工程兼容：保留同名 error（本工程目前不使用 OrderExist，但不影响）
    error OrderExist(string msg);
    error VaultIsNull();
    error ParamError();

    /// @notice 节点购买事件
    /// @param nodeType 1=star小节点，2=galaxy大节点
    /// @param amount 购买份数
    /// @param totalPrice 订单总金额（USDT，18位）
    event DepositToken(
        address indexed from,
        address indexed to,
        uint8 indexed nodeType,
        uint256 orderNo,
        uint256 amount,
        uint256 totalPrice
    );
    event VaultsChanged(uint256 count);
    event RouterChanged(address indexed oldRouter, address indexed newRouter);
    event NodePriceSet(uint256 starNodePrice, uint256 galaxyNodePrice);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(address owner_, address _usdt, address _accountManager, address _nodeManager, address _router)
        external
        initializer
    {
        require(owner_ != address(0), "BN: zero owner");
        require(_usdt != address(0), "BN: zero USDT");
        require(_accountManager != address(0), "BN: zero accountManager");
        require(_nodeManager != address(0), "BN: zero nodeManager");
        require(_router != address(0), "BN: zero router");
        __Ownable_init(owner_);

        USDT = IERC20(_usdt);
        accountManager = AccountManager(_accountManager);
        nodeManager = _nodeManager;

        router = _router;
        orderId = 1;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function changeVaults(address[] memory _vaults) external onlyOwner {
        vaults = _vaults;
        emit VaultsChanged(_vaults.length);
    }

    function changeRouter(address newRouter) external onlyOwner {
        require(newRouter != address(0), "BN: zero router");
        address old = router;
        router = newRouter;
        emit RouterChanged(old, newRouter);
    }

    /**
     * @notice 旧工程兼容：initV2 仅用于设置 router
     * @dev 等价于 changeRouter
     */
    function initV2(address _router) external onlyOwner {
        require(_router != address(0), "BN: zero router");
        address old = router;
        router = _router;
        emit RouterChanged(old, _router);
    }

    /**
     * @notice 旧工程兼容：设置 ops 授权
     */
    function setOps(address op, bool auth) external onlyOwner {
        ops[op] = auth;
    }

    /**
     * @notice 设置节点价格（USDT 计价）
     */
    function setNodePrice(uint256 _starNodePrice, uint256 _galaxyNodePrice) external onlyOwner {
        if (_starNodePrice == 0 || _galaxyNodePrice == 0) revert ParamError();
        starNodePrice = _starNodePrice;
        galaxyNodePrice = _galaxyNodePrice;
        emit NodePriceSet(_starNodePrice, _galaxyNodePrice);
    }

    function getNodePrice() external view returns (uint256 _starNodePrice, uint256 _galaxyNodePrice) {
        return (starNodePrice, galaxyNodePrice);
    }

    function getOrder(uint256 _orderNo) external view returns (Order memory _order) {
        return orders[_orderNo];
    }

    /**
     * @notice 链上购买节点（USDT + Router 兑换 + vaults 轮询收款）
     * @param nodeType 1=star(小节点), 2=galaxy(大节点)
     * @param amount 份数
     */
    function buyNode(uint8 nodeType, uint256 amount) external {
        if (nodeType == 0 || nodeType > 2) revert ParamError();
        if (amount == 0) revert ParamError();
        if (vaults.length == 0) revert VaultIsNull();
        require(accountManager.isRegistered(msg.sender), "BN: not registered");

        address receiveAddr = vaults[orderId % vaults.length];

        uint256 price = nodeType == STAR ? starNodePrice : galaxyNodePrice;
        uint256 totalPrice = amount * price;

        // 1) 收 USDT
        USDT.safeTransferFrom(msg.sender, address(this), totalPrice);
        // 2) approve 给 router
        USDT.safeIncreaseAllowance(router, totalPrice);
        // 3) 参考旧工程做一次“兑换循环”（USDT->WETH->USDT）后把 USDT 打到 vault
        _exchange(totalPrice, receiveAddr);

        // 4) 记录订单（对齐旧工程字段）
        orders[orderId] = Order({
            orderNo: orderId,
            token: address(USDT),
            from: msg.sender,
            to: receiveAddr,
            amount: amount,
            price: price,
            nodeType: nodeType,
            blockNumber: block.number,
            timestamp: block.timestamp
        });
        emit DepositToken(msg.sender, receiveAddr, nodeType, orderId, amount, totalPrice);

        // 5) 写入 NodeManager（用户↔节点份数）
        INodeManagerPurchase(nodeManager).recordPurchase(msg.sender, _toInternalNodeType(nodeType), amount);

        orderId++;
    }

    function _exchange(uint256 amountIn, address receiveAddr) internal {
        address wbnb = IRouterLike(router).WETH();

        address[] memory path = new address[](2);
        path[0] = address(USDT);
        path[1] = wbnb;
        uint256 amountOutMin = IRouterLike(router).getAmountsOut(amountIn, path)[1] * 98 / 100;
        IRouterLike(router).swapExactTokensForTokens(amountIn, amountOutMin, path, address(this), block.timestamp + 60);

        uint256 wbnbBalance = IERC20(wbnb).balanceOf(address(this));
        IERC20(wbnb).approve(router, wbnbBalance);

        path[0] = wbnb;
        path[1] = address(USDT);
        amountOutMin = IRouterLike(router).getAmountsOut(wbnbBalance, path)[1] * 98 / 100;
        IRouterLike(router).swapExactTokensForTokens(wbnbBalance, amountOutMin, path, receiveAddr, block.timestamp + 60);
    }

    function _toInternalNodeType(uint8 nodeType) internal pure returns (uint8) {
        // NodeManager 内部枚举：0=SMALL,1=BIG
        return nodeType == STAR ? 0 : 1;
    }

    /**
     * @notice 测试网专用：直接购买节点，跳过 DEX 兑换
     * @dev 仅用于测试网，主网应使用 buyNode
     */
    function buyNodeDirect(uint8 nodeType, uint256 amount) external {
        if (nodeType == 0 || nodeType > 2) revert ParamError();
        if (amount == 0) revert ParamError();
        if (vaults.length == 0) revert VaultIsNull();
        require(accountManager.isRegistered(msg.sender), "BN: not registered");

        address receiveAddr = vaults[orderId % vaults.length];

        uint256 price = nodeType == STAR ? starNodePrice : galaxyNodePrice;
        uint256 totalPrice = amount * price;

        // 直接收 USDT 到 vault（跳过 DEX 兑换）
        USDT.safeTransferFrom(msg.sender, receiveAddr, totalPrice);

        // 记录订单
        orders[orderId] = Order({
            orderNo: orderId,
            token: address(USDT),
            from: msg.sender,
            to: receiveAddr,
            amount: amount,
            price: price,
            nodeType: nodeType,
            blockNumber: block.number,
            timestamp: block.timestamp
        });
        emit DepositToken(msg.sender, receiveAddr, nodeType, orderId, amount, totalPrice);

        // 写入 NodeManager
        INodeManagerPurchase(nodeManager).recordPurchase(msg.sender, _toInternalNodeType(nodeType), amount);

        orderId++;
    }
}


