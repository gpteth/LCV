// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";

import {AccountManager} from "../../src/account/AccountManager.sol";
import {NodeManager} from "../../src/node/NodeManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";

/**
 * @notice Milestone3 / Week1：AccountManager 单元测试（流程优先版）
 * 目标：把“注册自动建钱包 + 推荐关系 + 账号迁移 + 历史导入时间锁”跑通。
 */
contract AccountManagerTest is Test {
    /// @notice OpenZeppelin v5 Ownable 使用自定义错误：
    /// error OwnableUnauthorizedAccount(address account);
    bytes4 internal constant OWNABLE_UNAUTHORIZED_SELECTOR = bytes4(keccak256("OwnableUnauthorizedAccount(address)"));

    address amOwner = makeAddr("amOwner");//amOwner是AccountManager所有者
    address factoryOwner = makeAddr("factoryOwner");

    address root = makeAddr("root"); // 推荐链上“根账号”（referrer=0）
    address ref1 = makeAddr("ref1");//ref1是推荐人
    address user = makeAddr("user");//user是用户
    address child1 = makeAddr("child1");//child1是子用户
    address child2 = makeAddr("child2");//child2是子用户
    address newUser = makeAddr("newUser");//newUser是新用户

    MockERC20 eph;
    MockERC20 lcv;
    MockInteractionContract mockIC;
    UserWallet impl;
    UserWalletFactory factory;
    AccountManager am;
    NodeManager nm;
    address purchaseCaller = makeAddr("purchaseCaller");

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");//mock代币EPH
        lcv = new MockERC20("LCV", "LCV");//mock代币LCV
        mockIC = new MockInteractionContract(makeAddr("rewardReceiver"));//mock交互合约

        impl = new UserWallet();//部署UserWallet合约

        vm.prank(factoryOwner);//factoryOwner是工厂所有者
        factory = new UserWalletFactory();//部署UserWalletFactory合约（升级版：initialize）
        factory.initialize(factoryOwner, address(impl), address(eph), address(lcv), address(mockIC));

        vm.prank(amOwner);//amOwner是AccountManager所有者
        am = new AccountManager();//部署AccountManager合约（升级版：initialize）
        am.initialize(amOwner, address(factory));

        // NodeManager：用于验证“账号迁移时节点也迁移”
        nm = new NodeManager(); //部署NodeManager合约（升级版：initialize）
        nm.initialize(amOwner, address(am), address(lcv));
        vm.prank(amOwner);//amOwner是AccountManager所有者
        am.setNodeManager(address(nm));

        // 配置节点参数 + 授权购买入口（recordPurchase 需要 purchaseCaller）
        vm.startPrank(amOwner);
        nm.setNodeConfig(uint8(NodeManager.NodeType.SMALL), 10_000, 1);//配置小节点参数
        nm.setNodeConfig(uint8(NodeManager.NodeType.BIG), 10_000, 1);//配置大节点参数
        nm.setPurchaseCaller(purchaseCaller, true);//授权购买入口
        vm.stopPrank();
    }

    // ========= 注册 =========
    function test_register_creates_wallet_and_records_referrer() public 
    {
        // 1) 先注册推荐人 ref1（无推荐人）
        vm.prank(ref1);//ref1是推荐人
        address wRef1 = am.register(address(0));//注册推荐人
        assertTrue(wRef1 != address(0));//wRef1不为0
        // ✅ 验收点：钱包里记录的 user 必须是注册的 EOA（ref1）
        assertEq(UserWallet(payable(wRef1)).user(), ref1);
        assertEq(am.getReferrer(ref1), address(0));//ref1的推荐人为0
        assertEq(am.getWallet(ref1), wRef1);//ref1的钱包为wRef1
        assertTrue(am.isRegistered(ref1));//ref1已注册
        assertEq(factory.userWallets(ref1), wRef1);//ref1的钱包为wRef1

        // 2) user 注册，并指定 ref1 为推荐人
        vm.prank(user);
        address wUser = am.register(ref1);

        assertTrue(wUser != address(0));
        // ✅ 验收点：钱包里记录的 user 必须是注册的 EOA（user）
        assertEq(UserWallet(payable(wUser)).user(), user);
        assertEq(am.getReferrer(user), ref1);
        assertEq(am.getWallet(user), wUser);
        assertTrue(am.isRegistered(user));

        address[] memory direct = am.getDirectReferrals(ref1);
        assertEq(direct.length, 1);
        assertEq(direct[0], user);
    }

    function test_register_referrer_not_registered_reverts() public {
        vm.prank(user);
        vm.expectRevert(bytes("AM: referrer not registered"));
        am.register(ref1); // ref1 未注册
    }

    function test_register_self_ref_reverts() public {
        vm.prank(user);
        vm.expectRevert(bytes("AM: self ref"));
        am.register(user);
    }

    function test_register_twice_reverts() public {
        vm.prank(user);
        am.register(address(0));

        vm.prank(user);
        vm.expectRevert(bytes("AM: already registered"));
        am.register(address(0));
    }

    function test_register_reuses_existing_wallet_if_precreated() public {
        // 先通过 factory 直接创建钱包
        vm.prank(user);
        address pre = factory.createWallet(user);
        assertEq(factory.totalWallets(), 1);

        // 再注册，应复用同一个 wallet，且不会再增加 totalWallets
        vm.prank(user);
        address w = am.register(address(0));
        assertEq(w, pre);
        assertEq(factory.totalWallets(), 1);
        assertEq(am.getWallet(user), pre);
    }

    // ========= 账号迁移 =========
    function test_updateAccount_migrates_relationships() public {
        // parent(ref1) 注册
        vm.prank(ref1);
        am.register(address(0));

        // old user 注册到 ref1
        vm.prank(user);
        address oldWallet = am.register(ref1);

        // old user 买节点（模拟：通过 purchaseCaller 记录份数）
        vm.prank(purchaseCaller);
        nm.recordPurchase(user, uint8(NodeManager.NodeType.SMALL), 2);
        vm.prank(purchaseCaller);
        nm.recordPurchase(user, uint8(NodeManager.NodeType.BIG), 1);

        // 分配一次节点奖励，让 oldUser 有 pendingRewards（迁移后应能被 newUser 领取）
        lcv.mint(address(nm), 1_000e18);
        nm.distributeRewards(300e18, 200e18);
        uint256 pendingBefore = nm.pendingRewards(user);
        assertTrue(pendingBefore > 0);

        // child1/child2 注册到 old user
        vm.prank(child1);
        am.register(user);
        vm.prank(child2);
        am.register(user);

        // 迁移 user -> newUser
        vm.prank(amOwner);
        address newWallet = am.updateAccount(user, newUser);

        // old 被清空
        assertFalse(am.isRegistered(user));
        assertEq(am.getWallet(user), address(0));
        assertEq(am.getReferrer(user), address(0));

        // ✅ 节点也应迁移：份数从 old -> new，pendingRewards 也从 old -> new
        (uint256 oldSmall, uint256 oldBig) = _getShares(user);
        (uint256 newSmall, uint256 newBig) = _getShares(newUser);
        assertEq(oldSmall, 0);
        assertEq(oldBig, 0);
        assertEq(newSmall, 2);
        assertEq(newBig, 1);

        assertEq(nm.pendingRewards(user), 0);
        assertEq(nm.pendingRewards(newUser), pendingBefore);

        // holders 列表：应当把 old 替换为 new（这里本测试只有一个 holder）
        assertEq(nm.holdersCount(), 1);
        assertEq(nm.holders(0), newUser);

        // new 继承 referrer
        assertTrue(am.isRegistered(newUser));
        assertEq(am.getReferrer(newUser), ref1);
        assertEq(am.getWallet(newUser), newWallet);
        assertTrue(newWallet != address(0));

        // children 的 referrer 更新
        assertEq(am.getReferrer(child1), newUser);
        assertEq(am.getReferrer(child2), newUser);

        // new 的直推列表包含 child1/child2
        address[] memory directNew = am.getDirectReferrals(newUser);
        assertEq(directNew.length, 2);
        assertEq(directNew[0], child1);
        assertEq(directNew[1], child2);

        // parent 的直推列表里 old 被替换为 new
        address[] memory directParent = am.getDirectReferrals(ref1);
        assertEq(directParent.length, 1);
        assertEq(directParent[0], newUser);

        // 事件里 oldWallet/newWallet 只是记录用：old wallet 仍然存在（资产不自动迁移）
        assertTrue(oldWallet != address(0));
        assertTrue(newWallet != address(0));
    }

    function _getShares(address u) internal view returns (uint256 smallShares, uint256 bigShares) {
        (smallShares, bigShares) = nm.userNodes(u);
    }

    function test_updateAccount_onlyOwner_reverts() public {
        vm.prank(user);
        am.register(address(0));

        vm.prank(ref1);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, ref1));
        am.updateAccount(user, newUser);
    }

    function test_updateAccount_reverts_on_invalid_inputs() public {
        // old 未注册
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: old not registered"));
        am.updateAccount(user, newUser);

        // 注册 old
        vm.prank(user);
        am.register(address(0));

        // new 已注册
        vm.prank(newUser);
        am.register(address(0));

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: new already registered"));
        am.updateAccount(user, newUser);

        // zero / same
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: zero"));
        am.updateAccount(address(0), newUser);

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: zero"));
        am.updateAccount(user, address(0));

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: same"));
        am.updateAccount(user, user);
    }

    // ========= 历史导入（时间锁） =========
    function test_queueHistoricalSync_eta_too_soon_reverts() public {
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: eta too soon"));
        am.queueHistoricalSync(block.timestamp); // 太早
    }

    function test_syncHistoricalAccounts_requires_queue_and_eta() public {
        // 先注册一个 ref1，后续历史导入时用作推荐人
        vm.prank(ref1);
        am.register(address(0));

        // queue
        uint256 eta = block.timestamp + 1 hours;
        vm.prank(amOwner);
        am.queueHistoricalSync(eta);

        address[] memory users = new address[](2);
        users[0] = root;
        users[1] = user;

        address[] memory refs = new address[](2);
        refs[0] = address(0);
        refs[1] = ref1;

        // eta 前不能 sync
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: not ready"));
        am.syncHistoricalAccounts(users, refs);

        // warp 到 eta
        vm.warp(eta);

        vm.prank(amOwner);
        am.syncHistoricalAccounts(users, refs);

        assertTrue(am.isRegistered(root));
        assertTrue(am.isRegistered(user));
        assertEq(am.getReferrer(user), ref1);

        // 工厂应为他们创建钱包（或复用）
        assertTrue(am.getWallet(root) != address(0));
        assertTrue(am.getWallet(user) != address(0));

        address[] memory direct = am.getDirectReferrals(ref1);
        // ref1 至少有 1 个直推（user），不强制顺序
        assertEq(direct.length, 1);
        assertEq(direct[0], user);
    }

    function test_syncHistoricalAccounts_input_checks_revert() public {
        // queue 并 warp
        uint256 eta = block.timestamp + 1 hours;
        vm.prank(amOwner);
        am.queueHistoricalSync(eta);
        vm.warp(eta);

        // empty
        address[] memory emptyUsers = new address[](0);
        address[] memory emptyRefs = new address[](0);
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: empty"));
        am.syncHistoricalAccounts(emptyUsers, emptyRefs);

        // length mismatch
        address[] memory u1 = new address[](1);
        u1[0] = user;
        address[] memory r2 = new address[](2);
        r2[0] = address(0);
        r2[1] = address(0);
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: length mismatch"));
        am.syncHistoricalAccounts(u1, r2);

        // too many
        address[] memory u101 = new address[](101);
        address[] memory r101 = new address[](101);
        for (uint256 i = 0; i < 101; i++) {
            u101[i] = makeAddr(string.concat("u", vm.toString(i)));
            r101[i] = address(0);
        }
        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: too many"));
        am.syncHistoricalAccounts(u101, r101);
    }

    function test_syncHistoricalAccounts_referrer_must_be_registered_reverts() public {
        // queue 并 warp
        uint256 eta = block.timestamp + 1 hours;
        vm.prank(amOwner);
        am.queueHistoricalSync(eta);
        vm.warp(eta);

        address[] memory users = new address[](1);
        users[0] = user;
        address[] memory refs = new address[](1);
        refs[0] = ref1; // 未注册

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: referrer not registered"));
        am.syncHistoricalAccounts(users, refs);
    }

    function test_lockHistoricalSync_blocks_future_queue_and_sync() public {
        vm.prank(amOwner);
        am.lockHistoricalSync();

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: sync locked"));
        am.queueHistoricalSync(block.timestamp + 2 hours);

        address[] memory users = new address[](1);
        address[] memory refs = new address[](1);
        users[0] = user;
        refs[0] = address(0);

        vm.prank(amOwner);
        vm.expectRevert(bytes("AM: sync locked"));
        am.syncHistoricalAccounts(users, refs);
    }
}


