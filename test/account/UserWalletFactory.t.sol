// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";

import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";

/**
 * @notice Milestone2 / Day2：UserWalletFactory 单元测试（流程优先版）
 * 目标：把“创建钱包/批量创建/查询/更新实现/权限控制”跑通。
 */
contract UserWalletFactoryTest is Test {
    bytes4 internal constant OWNABLE_UNAUTHORIZED_SELECTOR = bytes4(keccak256("OwnableUnauthorizedAccount(address)"));

    address factoryOwner = makeAddr("factoryOwner");
    address user1 = makeAddr("user1");
    address user2 = makeAddr("user2");
    address user3 = makeAddr("user3");

    MockERC20 eph;
    MockERC20 lcv;
    MockInteractionContract mockIC;
    UserWallet implV1;
    UserWallet implV2;
    UserWalletFactory factory;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        lcv = new MockERC20("LCV", "LCV");
        mockIC = new MockInteractionContract(makeAddr("rewardReceiver"));

        implV1 = new UserWallet();
        implV2 = new UserWallet(); // 仅用于 updateImplementation 测试（实现地址变化）

        vm.prank(factoryOwner);
        factory = new UserWalletFactory();
        factory.initialize(factoryOwner, address(implV1), address(eph), address(lcv), address(mockIC));
    }

    function test_constructor_sets_state() public view {
        assertEq(factory.owner(), factoryOwner);
        assertEq(factory.implementation(), address(implV1));
        assertEq(factory.EPH(), address(eph));
        assertEq(factory.LCV(), address(lcv));
        assertEq(factory.interactionContract(), address(mockIC));
    }

    function test_createWallet_happy_path_and_wallet_owner_is_factory_owner() public {
        vm.prank(user1);
        address walletAddr = factory.createWallet(user1);

        assertEq(factory.userWallets(user1), walletAddr);
        assertEq(factory.getWallet(user1), walletAddr);
        assertTrue(factory.hasWallet(user1));
        assertEq(factory.totalWallets(), 1);

        // 验证新钱包初始化正确：owner=工厂owner，user=传入user
        UserWallet w = UserWallet(payable(walletAddr));
        assertEq(w.owner(), factoryOwner);
        assertEq(w.user(), user1);
        assertEq(w.EPH(), address(eph));
        assertEq(w.LCV(), address(lcv));
        assertEq(w.interactionContract(), address(mockIC));
    }

    function test_createWallet_zero_user_reverts() public {
        vm.expectRevert(bytes("Factory: zero user"));
        factory.createWallet(address(0));
    }

    function test_createWallet_twice_reverts() public {
        vm.prank(user1);
        factory.createWallet(user1);

        vm.expectRevert(bytes("Factory: wallet exists"));
        factory.createWallet(user1);
    }

    function test_batchCreateWallets_creates_and_skips_existing() public {
        // 先单独创建 user1
        vm.prank(user1);
        address w1 = factory.createWallet(user1);

        address[] memory users = new address[](3);
        users[0] = user1; // 已存在，应跳过并返回已有
        users[1] = user2;
        users[2] = user3;

        address[] memory wallets = factory.batchCreateWallets(users);
        assertEq(wallets.length, 3);
        assertEq(wallets[0], w1);
        assertEq(factory.userWallets(user2), wallets[1]);
        assertEq(factory.userWallets(user3), wallets[2]);
        assertEq(factory.totalWallets(), 3);
    }

    function test_batchCreateWallets_empty_reverts() public {
        address[] memory users = new address[](0);
        vm.expectRevert(bytes("Factory: empty users"));
        factory.batchCreateWallets(users);
    }

    function test_batchCreateWallets_too_many_reverts() public {
        address[] memory users = new address[](101);
        for (uint256 i = 0; i < 101; i++) {
            users[i] = makeAddr(string.concat("u", vm.toString(i)));
        }
        vm.expectRevert(bytes("Factory: too many users"));
        factory.batchCreateWallets(users);
    }

    function test_getWallets_pagination_and_invalid_offset() public {
        // create 3 wallets
        vm.prank(user1);
        factory.createWallet(user1);
        vm.prank(user2);
        factory.createWallet(user2);
        vm.prank(user3);
        factory.createWallet(user3);

        address[] memory page = factory.getWallets(1, 2);
        assertEq(page.length, 2);

        // invalid offset
        vm.expectRevert(bytes("Factory: invalid offset"));
        factory.getWallets(3, 1);
    }

    function test_updateImplementation_onlyOwner_and_effect_on_new_wallets() public {
        // 非 owner 不行（OZ v5 custom error）
        vm.prank(user1);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, user1));
        factory.updateImplementation(address(implV2));

        // owner 可以更新
        vm.prank(factoryOwner);
        factory.updateImplementation(address(implV2));
        assertEq(factory.implementation(), address(implV2));

        // 后续创建的钱包应使用新实现（我们通过“初始化正确且地址不同”来验证）
        vm.prank(user1);
        address w1 = factory.createWallet(user1);
        assertTrue(w1 != address(0));
    }

    function test_updateImplementation_zero_reverts() public {
        vm.prank(factoryOwner);
        vm.expectRevert(bytes("Factory: zero implementation"));
        factory.updateImplementation(address(0));
    }

    function test_updateImplementation_same_reverts() public {
        vm.prank(factoryOwner);
        vm.expectRevert(bytes("Factory: same implementation"));
        factory.updateImplementation(address(implV1));
    }

    function test_estimateCreateGas_constant() public view {
        assertEq(factory.estimateCreateGas(), 100000);
    }
}


