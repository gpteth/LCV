// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {NodeManager} from "../../src/node/NodeManager.sol";
import {BuyNode} from "../../src/node/BuyNode.sol";
import {ThreeBuyNode} from "../../src/node/ThreeBuyNode.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";
import {MockRouterLike} from "../mocks/MockRouterLike.sol";
import {MockDeBoxShares} from "../mocks/MockDeBoxShares.sol";

/**
 * @notice NodeManager 重写版单元测试
 * 目标：
 * - 两种购买方式都要：
 *   1) BuyNode（链上买，扣 USDT + Router 兑换 + vault 收款）
 *   2) ThreeBuyNode（第三方/后台买，只同步结果）
 * - NodeManager 负责：用户↔节点份数、税收分配、奖励提取（到 UserWallet）
 */
contract NodeManagerTest is Test {
    bytes4 internal constant OWNABLE_UNAUTHORIZED_SELECTOR = bytes4(keccak256("OwnableUnauthorizedAccount(address)"));

    address factoryOwner = makeAddr("factoryOwner");
    address amOwner = makeAddr("amOwner");
    address nmOwner = makeAddr("nmOwner");
    address bnOwner = makeAddr("bnOwner");
    address tbnOwner = makeAddr("tbnOwner");

    address vault1 = makeAddr("vault1"); // BuyNode vault 收款地址（轮询）
    address vault2 = makeAddr("vault2");
    address taxCaller = makeAddr("taxCaller");
    address operator = makeAddr("operator"); // ThreeBuyNode operator

    address user1 = makeAddr("user1");
    address user2 = makeAddr("user2");
    address buyer = makeAddr("buyer");

    MockERC20 eph; // 仅用于 UserWalletFactory / InteractionContract 体系（与 BuyNode 支付币无关）
    MockERC20 usdt;
    MockERC20 wbnb;
    MockRouterLike router;
    MockDeBoxShares deBoxShares;
    MockERC20 lcv;
    MockInteractionContract mockIC;

    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    NodeManager nm;
    BuyNode buyNode;
    ThreeBuyNode threeBuyNode;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        usdt = new MockERC20("USDT", "USDT");
        wbnb = new MockERC20("WBNB", "WBNB");
        router = new MockRouterLike(address(wbnb));
        deBoxShares = new MockDeBoxShares();
        lcv = new MockERC20("LCV", "LCV");
        mockIC = new MockInteractionContract(makeAddr("rewardReceiver"));

        impl = new UserWallet();

        vm.prank(factoryOwner);
        factory = new UserWalletFactory();
        factory.initialize(factoryOwner, address(impl), address(eph), address(lcv), address(mockIC));

        vm.prank(amOwner);
        am = new AccountManager();
        am.initialize(amOwner, address(factory));

        vm.prank(nmOwner);
        nm = new NodeManager();
        nm.initialize(nmOwner, address(am), address(lcv));

        // ✅ 新规则依赖：AccountManager 需要知道 NodeManager，才能执行“有节点等级最低 V1”
        vm.prank(amOwner);
        am.setNodeManager(address(nm));

        // 部署两个“购买入口合约”
        vm.prank(bnOwner);
        buyNode = new BuyNode();
        buyNode.initialize(bnOwner, address(usdt), address(am), address(nm), address(router));
        vm.prank(tbnOwner);
        threeBuyNode = new ThreeBuyNode();
        threeBuyNode.initialize(tbnOwner, address(am), address(nm), address(usdt), address(router), address(deBoxShares));

        // NodeManager 授权购买入口合约
        vm.startPrank(nmOwner);
        nm.setNodeConfig(uint8(NodeManager.NodeType.SMALL), 10_000, 1); // weight=1
        nm.setNodeConfig(uint8(NodeManager.NodeType.BIG), 1000, 10); // weight=10
        nm.setTaxCaller(taxCaller);
        nm.setPurchaseCaller(address(buyNode), true);
        nm.setPurchaseCaller(address(threeBuyNode), true);
        vm.stopPrank();

        // 配置 BuyNode 的 vaults（旧工程风格）
        vm.prank(bnOwner);
        {
            address[] memory vaults = new address[](2);
            vaults[0] = vault1;
            vaults[1] = vault2;
            buyNode.changeVaults(vaults);
        }

        // 配置 ThreeBuyNode 的 vaults（同样轮询）
        vm.prank(tbnOwner);
        {
            address[] memory vaults = new address[](2);
            vaults[0] = vault1;
            vaults[1] = vault2;
            threeBuyNode.changeVaults(vaults);
        }

        // 让 Router 有足够的 WBNB/USDT 作为 swap 输出（MockRouterLike 会直接转出 tokenOut）
        wbnb.mint(address(router), 1_000_000e18);
        usdt.mint(address(router), 1_000_000e18);

        // 给用户一些 USDT（用于 BuyNode 购买）
        usdt.mint(user1, 100_000e18);
        usdt.mint(user2, 200_000e18);
    }

    function _register(address u, address ref) internal returns (address wallet) {
        vm.prank(u);
        wallet = am.register(ref);
    }

    function test_buyNode_requires_registered() public {
        vm.startPrank(user1);
        usdt.approve(address(buyNode), 1e18);
        vm.expectRevert(bytes("BN: not registered"));
        buyNode.buyNode(1, 1); // 1=star
        vm.stopPrank();
    }

    function test_buyNode_happy_path_transfers_usdt_to_vault_and_records_shares_and_grants_v1() public {
        _register(user1, address(0));

        // orderId 初始为 1，vault = vaults[1 % 2] = vault2
        uint256 vaultBefore = usdt.balanceOf(vault2);
        uint256 totalPrice = buyNode.starNodePrice() * 2;

        vm.startPrank(user1);
        usdt.approve(address(buyNode), totalPrice);
        buyNode.buyNode(1, 2); // star(小节点) 2份
        vm.stopPrank();

        assertEq(usdt.balanceOf(vault2), vaultBefore + totalPrice);
        assertEq(am.getLevel(user1), 1, "buy node should grant at least V1");

        (uint256 smallShares, uint256 bigShares) = _getShares(user1);
        assertEq(smallShares, 2);
        assertEq(bigShares, 0);
        assertEq(nm.holdersCount(), 1);
    }

    function test_buyNode_sold_out_reverts() public {
        _register(user1, address(0));
        _register(user2, address(0));

        // 将 BIG maxSupply 改成 1
        vm.prank(nmOwner);
        nm.setNodeConfig(uint8(NodeManager.NodeType.BIG), 1, 10);

        uint256 p = buyNode.galaxyNodePrice();
        vm.startPrank(user1);
        usdt.approve(address(buyNode), p);
        buyNode.buyNode(2, 1); // galaxy(大节点) 1份
        vm.stopPrank();

        vm.startPrank(user2);
        usdt.approve(address(buyNode), p);
        vm.expectRevert(bytes("NM: sold out"));
        buyNode.buyNode(2, 1);
        vm.stopPrank();
    }

    function test_distributeRewards_splits_by_weight_and_claim_sends_to_userwallet() public {
        // 注册并买节点
        address w1 = _register(user1, address(0));
        address w2 = _register(user2, address(0));

        // user1: BIG 1 份（权重 10）
        uint256 p = buyNode.galaxyNodePrice();
        vm.startPrank(user1);
        usdt.approve(address(buyNode), p);
        buyNode.buyNode(2, 1);
        vm.stopPrank();

        // user2: BIG 3 份（权重 30）
        vm.startPrank(user2);
        usdt.approve(address(buyNode), p * 3);
        buyNode.buyNode(2, 3);
        vm.stopPrank();

        // 预存 LCV 到 NodeManager，用于发奖（MVP 要求余额足够）
        lcv.mint(address(nm), 1000e18);

        // 分配 BIG 奖励 400 LCV（user1 25%，user2 75%）
        vm.prank(taxCaller);
        nm.distributeRewards(400e18, 0);

        assertEq(nm.pendingRewards(user1), 100e18);
        assertEq(nm.pendingRewards(user2), 300e18);

        // user1 claim：LCV 进 UserWallet（不是 EOA）
        vm.prank(user1);
        nm.claimRewards();
        assertEq(lcv.balanceOf(w1), 100e18);
        assertEq(nm.pendingRewards(user1), 0);

        // user2 claim
        vm.prank(user2);
        nm.claimRewards();
        assertEq(lcv.balanceOf(w2), 300e18);
        assertEq(nm.pendingRewards(user2), 0);
    }

    function test_distributeRewards_only_taxCaller_reverts() public {
        _register(user1, address(0));

        uint256 p = buyNode.galaxyNodePrice();
        vm.startPrank(user1);
        usdt.approve(address(buyNode), p);
        buyNode.buyNode(2, 1);
        vm.stopPrank();

        lcv.mint(address(nm), 100e18);

        vm.prank(user1);
        vm.expectRevert(bytes("NM: not tax caller"));
        nm.distributeRewards(100e18, 0);
    }

    function test_claimRewards_no_rewards_reverts() public {
        _register(user1, address(0));

        vm.prank(user1);
        vm.expectRevert(bytes("NM: no rewards"));
        nm.claimRewards();
    }

    function test_setNodeConfig_onlyOwner() public {
        vm.prank(user1);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, user1));
        nm.setNodeConfig(uint8(NodeManager.NodeType.SMALL), 1, 1);
    }

    function test_threeBuyNode_happy_path_splits_95_to_vault_and_5_to_deBox_and_records_shares() public {
        _register(user1, address(0));

        // orderId 初始为 1，vault = vaults[1 % 2] = vault2
        uint256 vaultBefore = usdt.balanceOf(vault2);
        uint256 deBoxBefore = usdt.balanceOf(address(deBoxShares));
        uint256 totalPrice = threeBuyNode.starNodePrice() * 2; // 2 份

        vm.startPrank(user1);
        usdt.approve(address(threeBuyNode), totalPrice);
        threeBuyNode.buyNode(1, 2);
        vm.stopPrank();

        // MockRouterLike 是 1:1，所以 unDistribute == totalPrice
        uint256 expectedDeBox = totalPrice * 5 / 100;
        uint256 expectedVault = totalPrice - expectedDeBox;

        assertEq(usdt.balanceOf(address(deBoxShares)), deBoxBefore + expectedDeBox, "5% should go to DeBox-Shares");
        assertEq(usdt.balanceOf(vault2), vaultBefore + expectedVault, "95% should go to vault");
        assertEq(am.getLevel(user1), 1, "third buy should grant at least V1");

        (uint256 smallShares, uint256 bigShares) = _getShares(user1);
        assertEq(smallShares, 2);
        assertEq(bigShares, 0);
    }

    function _getShares(address u) internal view returns (uint256 smallShares, uint256 bigShares) {
        (smallShares, bigShares) = nm.userNodes(u);
        return (smallShares, bigShares);
    }
}


