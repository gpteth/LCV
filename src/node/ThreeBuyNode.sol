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

/// @notice DeBox-Shares 接口（旧工程 donationToShares）
interface IDeBoxShares {
    function donationToShares(address token, uint256 amount) external;
}

/// @notice 与旧工程 BuyNode / ThreeBuyNode 同名结构（仅用于 order 记录/兼容旧监听）
struct Order {
    uint256 orderNo;
    address token;
    address from;
    address to;
    uint256 amount;
    uint256 price;
    uint256 nodeType; // 1:starNode,2:galaxyNode
    uint256 blockNumber;
    uint256 timestamp;
}

/**
 * @title ThreeBuyNode
 * @notice 第三方购节点入口（链上真实扣款，但分账不同）
 *
 * 参考旧工程：`lcv_contract-master-contract-src/contract/src/ThreeBuyNode.sol`
 * - 你确认的规则：
 *   - 正常购买（BuyNode）：100% 支付金额 → 6 个 vault 地址（按 orderId 轮询）
 *   - 第三方购买（ThreeBuyNode）：95% 支付金额 → 6 个 vault 地址（按 orderId 轮询），5% → DeBox-Shares
 */
contract ThreeBuyNode is Initializable, OwnableUpgradeable, UUPSUpgradeable {
    using SafeERC20 for IERC20;

    // 旧合约 nodeType：1=starNode, 2=galaxyNode
    uint8 internal constant STAR = 1;
    uint8 internal constant GALAXY = 2;

    AccountManager public accountManager;
    address public nodeManager;

    mapping(uint256 => Order) private orders;
    address[] public vaults;
    uint256 public orderId;
    uint256 public starNodePrice = 1000e18;
    uint256 public galaxyNodePrice = 5000e18;
    IERC20 public USDT;

    /// @notice v2 router
    address public router;
    /// @notice DeBox-Shares（5%）
    address public deBoxShares;

    /// @notice 旧工程兼容：保留 ops/setOps（当前逻辑不依赖，但便于兼容旧后台权限设计）
    mapping(address => bool) public ops;

    error VaultIsNull();
    error ParamError();

    /// @notice 节点购买事件
    /// @param nodeType 1=star小节点，2=galaxy大节点
    /// @param amount 购买份数
    /// @param totalPrice 订单总金额（USDT，18位）
    /// @dev 旧工程很多监听该事件名；这里直接在事件里补充 nodeType+totalPrice 便于区分和对账
    event DepositToken(
        address indexed from,
        address indexed to,
        uint8 indexed nodeType,
        uint256 orderNo,
        uint256 amount,
        uint256 totalPrice
    );
    event RouterChanged(address indexed oldRouter, address indexed newRouter);
    event DeBoxSharesChanged(address indexed oldAddr, address indexed newAddr);

    /// @custom:oz-upgrades-unsafe-allow constructor
    constructor() {
        _disableInitializers();
    }

    function initialize(
        address owner_,
        address _accountManager,
        address _nodeManager,
        address _usdt,
        address _router,
        address _deBoxShares
    ) external initializer {
        require(owner_ != address(0), "TBN: zero owner");
        require(_accountManager != address(0), "TBN: zero accountManager");
        require(_nodeManager != address(0), "TBN: zero nodeManager");
        require(_usdt != address(0), "TBN: zero usdt");
        require(_router != address(0), "TBN: zero router");
        require(_deBoxShares != address(0), "TBN: zero deBoxShares");
        __Ownable_init(owner_);
        accountManager = AccountManager(_accountManager);
        nodeManager = _nodeManager;
        USDT = IERC20(_usdt);
        router = _router;
        deBoxShares = _deBoxShares;
        orderId = 1;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    // ===== 旧工程兼容接口 =====
    function changeVaults(address[] memory _vaults) external onlyOwner {
        vaults = _vaults;
    }

    function setOps(address op, bool auth) external onlyOwner {
        ops[op] = auth;
    }

    function changeRouter(address newRouter) external onlyOwner {
        require(newRouter != address(0), "TBN: zero router");
        address old = router;
        router = newRouter;
        emit RouterChanged(old, newRouter);
    }

    function changeDeBoxShares(address newAddr) external onlyOwner {
        require(newAddr != address(0), "TBN: zero deBoxShares");
        address old = deBoxShares;
        deBoxShares = newAddr;
        emit DeBoxSharesChanged(old, newAddr);
    }

    function setNodePrice(uint256 _starNodePrice, uint256 _galaxyNodePrice) external onlyOwner {
        if (_starNodePrice == 0 || _galaxyNodePrice == 0) revert ParamError();
        starNodePrice = _starNodePrice;
        galaxyNodePrice = _galaxyNodePrice;
    }

    function getNodePrice() external view returns (uint256 _starNodePrice, uint256 _galaxyNodePrice) {
        return (starNodePrice, galaxyNodePrice);
    }

    function getOrder(uint256 _orderNo) external view returns (Order memory _order) {
        return orders[_orderNo];
    }

    /**
     * @param nodeType 1=star(小节点), 2=galaxy(大节点)
     * @param amount 份数
     */
    function buyNode(uint8 nodeType, uint256 amount) external {
        if (nodeType == 0 || nodeType > 2) revert ParamError();
        if (amount == 0) revert ParamError();
        if (vaults.length == 0) revert VaultIsNull();
        require(accountManager.isRegistered(msg.sender), "TBN: not registered");

        address receiveAddr = vaults[orderId % vaults.length];
        uint256 price = nodeType == STAR ? starNodePrice : galaxyNodePrice;
        uint256 totalPrice = amount * price;

        // 1) 收 USDT
        USDT.safeTransferFrom(msg.sender, address(this), totalPrice);
        // 2) approve 给 router
        USDT.safeIncreaseAllowance(router, totalPrice);
        // 3) 参考旧工程：兑换循环（USDT->WETH->USDT）先把 USDT 回到本合约
        _exchange(totalPrice, address(this));

        // 4) 分账：5% → DeBox-Shares；95% → vault
        uint256 unDistribute = USDT.balanceOf(address(this));
        uint256 toDeBoxAmount = unDistribute * 50 / 1000; // 5%
        if (toDeBoxAmount > 0) {
            USDT.safeIncreaseAllowance(deBoxShares, toDeBoxAmount);
            IDeBoxShares(deBoxShares).donationToShares(address(USDT), toDeBoxAmount);
        }
        uint256 toVaultAmount = USDT.balanceOf(address(this));
        if (toVaultAmount > 0) {
            USDT.safeTransfer(receiveAddr, toVaultAmount);
        }

        // 5) 记录订单 + 事件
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

        // 6) 写入 NodeManager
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
}


