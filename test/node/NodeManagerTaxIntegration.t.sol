// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";

import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {NodeManager} from "../../src/node/NodeManager.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {ThreeBuyNode} from "../../src/node/ThreeBuyNode.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";
import {MockRouterLike} from "../mocks/MockRouterLike.sol";
import {MockDeBoxShares} from "../mocks/MockDeBoxShares.sol";

/**
 * @notice 集成测试：LCVToken 节点税 → NodeManager.distributeRewards → claim 到 UserWallet
 *
 * 目标：
 * 1) user 先注册并买节点（成为 holder）
 * 2) 发生一笔“买入”（pair -> buyer），产生 3% 节点税（1.5% big + 1.5% small）
 * 3) NodeManager 收到节点税并自动 distribute（LCVToken autoDistributeNodeTax=true）
 * 4) user 的 pendingRewards 增加，claim 后 LCV 到 user 的 UserWallet
 */
contract NodeManagerTaxIntegrationTest is Test {
    uint256 internal constant ONE = 1e18;

    address owner = makeAddr("owner");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address pair = makeAddr("pair");
    address buyer = makeAddr("buyer");
    address treasury = makeAddr("treasury");

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address nmOwner = makeAddr("nmOwner");
    address tbnOwner = makeAddr("tbnOwner");

    address user1 = makeAddr("user1"); // 节点持有人

    MockERC20 eph;
    MockERC20 usdt;
    MockERC20 wbnb;
    MockRouterLike router;
    MockDeBoxShares deBoxShares;
    MockInteractionContract mockIC;

    LCVToken lcv;
    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    NodeManager nm;
    ThreeBuyNode threeBuyNode;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        usdt = new MockERC20("USDT", "USDT");
        wbnb = new MockERC20("WBNB", "WBNB");
        router = new MockRouterLike(address(wbnb));
        deBoxShares = new MockDeBoxShares();
        mockIC = new MockInteractionContract(makeAddr("rewardReceiver"));

        // 部署 LCVToken（升级版：initialize + setInteractionContract）
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        vm.prank(owner);
        lcv.setInteractionContract(address(mockIC));

        // 钱包系统（UserWalletFactory 的 LCV 指向真实 LCVToken）
        impl = new UserWallet();
        vm.prank(factoryOwner);
        factory = new UserWalletFactory();
        factory.initialize(factoryOwner, address(impl), address(eph), address(lcv), address(mockIC));
        vm.prank(amOwner);
        am = new AccountManager();
        am.initialize(amOwner, address(factory));

        // NodeManager（LCV 指向真实 LCVToken）
        vm.prank(nmOwner);
        nm = new NodeManager();
        nm.initialize(nmOwner, address(am), address(lcv));

        // ✅ 新规则依赖：AccountManager 需要知道 NodeManager，才能执行“有节点等级最低 V1”
        vm.prank(amOwner);
        am.setNodeManager(address(nm));

        // 部署 ThreeBuyNode（第三方购买同步入口）
        vm.prank(tbnOwner);
        threeBuyNode = new ThreeBuyNode();
        threeBuyNode.initialize(tbnOwner, address(am), address(nm), address(usdt), address(router), address(deBoxShares));
        {
            address[] memory vaults = new address[](1);
            vaults[0] = treasury;
            vm.prank(tbnOwner);
            threeBuyNode.changeVaults(vaults);
        }

        // 配置 NodeManager
        vm.startPrank(nmOwner);
        nm.setNodeConfig(uint8(NodeManager.NodeType.SMALL), 10_000, 1);
        nm.setNodeConfig(uint8(NodeManager.NodeType.BIG), 1000, 10);
        nm.setTaxCaller(address(lcv)); // ✅ 只有 LCVToken 能触发 distribute
        nm.setPurchaseCaller(address(threeBuyNode), true);
        vm.stopPrank();

        // 配置 LCVToken：pair + taxReceivers（保持兼容）+ NodeManager + autoDistribute
        // 注意：给 pair 预置余额必须在 setPair 之前，否则会被当成卖出扣税
        vm.prank(liquidityReceiver);
        lcv.transfer(pair, 10_000 * ONE);

        vm.startPrank(owner);
        lcv.setTaxReceivers(makeAddr("bigNodeLegacy"), makeAddr("smallNodeLegacy"));
        lcv.setPair(pair);
        lcv.setBuyEnabled(true);
        lcv.setNodeManager(address(nm));
        lcv.setAutoDistributeNodeTax(true);
        vm.stopPrank();

        // 给 Router 足够输出币（MockRouterLike 需要）
        wbnb.mint(address(router), 1_000_000e18);
        usdt.mint(address(router), 1_000_000e18);

        // 给 user1 一些 USDT 用于买节点
        usdt.mint(user1, 100_000e18);
    }

    function test_buy_tax_flows_into_nodeManager_and_claims_to_userwallet() public {
        // 1) user1 注册并买 SMALL 节点 1 份（成为 holder）
        vm.prank(user1);
        address wallet1 = am.register(address(0));
        assertTrue(wallet1 != address(0));

        // 第三方购买（链上扣款）：95%→vaults，5%→DeBox-Shares
        uint256 totalPrice = threeBuyNode.starNodePrice(); // 1 份
        vm.startPrank(user1);
        usdt.approve(address(threeBuyNode), totalPrice);
        threeBuyNode.buyNode(1, 1); // 1=star(小节点)
        vm.stopPrank();

        // 2) 触发一次“买入”：pair -> buyer 转 1000 LCV
        // buy tax = 3% = 30; big=15 small=15（small 有权重，big 无权重会先累计 carry）
        uint256 amount = 1_000 * ONE;
        vm.prank(pair);
        lcv.transfer(buyer, amount);

        // 3) NodeManager 应已拿到 30 LCV，并把 small=15 分配给 user1（因为只有他一个 small holder）
        assertEq(lcv.balanceOf(address(nm)), 30 * ONE);
        assertEq(nm.pendingRewards(user1), 15 * ONE);

        // 4) user1 领取：LCV 到 UserWallet
        vm.prank(user1);
        nm.claimRewards();

        assertEq(nm.pendingRewards(user1), 0);
        assertEq(lcv.balanceOf(wallet1), 15 * ONE);
    }
}


