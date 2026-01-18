// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

import {UserWallet} from "../../src/account/UserWallet.sol";
import {MockERC20} from "../mocks/MockERC20.sol";
import {MockInteractionContract} from "../mocks/MockInteractionContract.sol";

/**
 * @notice Milestone2 / Day1：UserWallet 单元测试（流程优先版）
 * 目标：先把“初始化 + 权限 + 资金存取 + DAPP 记账 + internalInterestU”跑通，
 * 复杂公式/更深的业务（债券/节点）后面再逐步接入。
 */
contract UserWalletTest is Test {
    /// @notice OpenZeppelin v5 Ownable/OwnableUpgradeable 使用自定义错误：
    /// error OwnableUnauthorizedAccount(address account);
    bytes4 internal constant OWNABLE_UNAUTHORIZED_SELECTOR = bytes4(keccak256("OwnableUnauthorizedAccount(address)"));

    // 角色
    address owner = makeAddr("walletOwner"); // 管理员（建议未来用多签）
    address user = makeAddr("userEOA");      // 用户 EOA（业务操作者）
    address auth = makeAddr("authContract"); // 授权合约（例如 BondCore/AccountManager）
    address receiver = makeAddr("receiver"); // 提现接收地址
    address rewardReceiver = makeAddr("rewardReceiver"); // 发奖合约（RewardDistributor）

    // 代币
    MockERC20 eph;
    MockERC20 lcv;

    // mock 交互合约
    MockInteractionContract mockIC;

    // 代理钱包
    UserWallet wallet;

    function setUp() public {
        eph = new MockERC20("EPH", "EPH");
        lcv = new MockERC20("LCV", "LCV");
        mockIC = new MockInteractionContract(rewardReceiver);

        wallet = _deployWalletProxy(owner, user, address(eph), address(lcv), address(mockIC));

        // 给 user 一些币用于存入测试
        eph.mint(user, 1_000e18);
        lcv.mint(user, 1_000e18);
    }

    // ========= 工具：部署 proxy 并初始化 =========
    function _deployWalletProxy(
        address _owner,
        address _user,
        address _eph,
        address _lcv,
        address _interaction
    ) internal returns (UserWallet w) {
        UserWallet impl = new UserWallet();
        bytes memory initData = abi.encodeWithSelector(
            UserWallet.initialize.selector,
            _owner,
            _user,
            _eph,
            _lcv,
            _interaction
        );
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        return UserWallet(address(proxy));
    }

    // ========= 1) 初始化 =========
    function test_initialize_sets_state() public view {
        assertEq(wallet.owner(), owner);
        assertEq(wallet.user(), user);
        assertEq(wallet.EPH(), address(eph));
        assertEq(wallet.LCV(), address(lcv));
        assertEq(wallet.interactionContract(), address(mockIC));
    }

    function test_initialize_cannot_be_called_twice() public {
        vm.prank(owner);
        vm.expectRevert(); // 再次 initialize 应该失败（Initializable）
        wallet.initialize(owner, user, address(eph), address(lcv), address(mockIC));
    }

    // ========= 2) 授权管理 =========
    function test_add_remove_authorized_only_owner() public {
        // 非 owner 不能 add
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, user));
        wallet.addAuthorizedContract(auth);

        // owner 可以 add
        vm.prank(owner);
        wallet.addAuthorizedContract(auth);
        assertTrue(wallet.authorizedContracts(auth));

        // owner 可以 remove
        vm.prank(owner);
        wallet.removeAuthorizedContract(auth);
        assertFalse(wallet.authorizedContracts(auth));
    }

    // ========= 3) EPH 存取 =========
    function test_depositEPH_only_user_or_authorized() public {
        // 未授权地址不能存
        vm.prank(receiver);
        vm.expectRevert("UserWallet: not authorized");
        wallet.depositEPH(1e18);

        // user 存入：需要 approve
        vm.startPrank(user);
        eph.approve(address(wallet), 100e18);
        wallet.depositEPH(100e18);
        vm.stopPrank();

        assertEq(eph.balanceOf(address(wallet)), 100e18);
        assertEq(wallet.balanceOfEPH(), 100e18);

        // 授权合约也能存（模拟 BondCore 等）
        vm.prank(owner);
        wallet.addAuthorizedContract(auth);

        eph.mint(auth, 10e18);
        vm.startPrank(auth);
        eph.approve(address(wallet), 10e18);
        wallet.depositEPH(10e18);
        vm.stopPrank();

        assertEq(wallet.balanceOfEPH(), 110e18);
    }

    function test_withdrawEPH_only_user_or_authorized_and_balance_checks() public {
        // 先存一点
        vm.startPrank(user);
        eph.approve(address(wallet), 50e18);
        wallet.depositEPH(50e18);
        vm.stopPrank();

        // 未授权不能提现
        vm.prank(receiver);
        vm.expectRevert("UserWallet: not authorized");
        wallet.withdrawEPH(1e18, receiver);

        // user 可以提
        vm.prank(user);
        wallet.withdrawEPH(10e18, receiver);
        assertEq(eph.balanceOf(receiver), 10e18);
        assertEq(wallet.balanceOfEPH(), 40e18);

        // 余额不足会失败
        vm.prank(user);
        vm.expectRevert("UserWallet: insufficient EPH");
        wallet.withdrawEPH(100e18, receiver);

        // to=0 会失败
        vm.prank(user);
        vm.expectRevert("UserWallet: zero to");
        wallet.withdrawEPH(1e18, address(0));
    }

    // ========= 4) 其他来源 LCV 存入 =========
    function test_depositOtherLCV_tracks_balance() public {
        vm.startPrank(user);
        lcv.approve(address(wallet), 123e18);
        wallet.depositOtherLCV(123e18);
        vm.stopPrank();

        assertEq(lcv.balanceOf(address(wallet)), 123e18);
        assertEq(wallet.otherSourceLCVBalance(), 123e18);
    }

    // ========= 5) DAPP 来源 LCV 记账 + 均价 =========
    function test_recordDappLCV_only_interaction_or_rewardReceiver() public {
        // 随便一个地址不能记账
        vm.prank(user);
        vm.expectRevert("UserWallet: only interaction/rewardReceiver/recorder");
        wallet.recordDappLCV(1e18, 1e18);

        // interactionContract 可以记账
        vm.prank(address(mockIC));
        wallet.recordDappLCV(10e18, 2e18);
        assertEq(wallet.dappSourceLCVBalance(), 10e18);
        assertEq(wallet.getDappAvgCostU(), 2e18);

        // rewardReceiver 也可以记账（由 mockIC.rewardReceiver() 决定）
        vm.prank(rewardReceiver);
        wallet.recordDappLCV(10e18, 4e18);

        // avgCost = (10*2 + 10*4)/20 = 3
        assertEq(wallet.dappSourceLCVBalance(), 20e18);
        assertEq(wallet.getDappAvgCostU(), 3e18);
    }

    // ========= 6) internalInterestU 纯记账 =========
    function test_internalInterestU_add_and_deduct() public {
        // 非授权不能操作
        vm.prank(receiver);
        vm.expectRevert("UserWallet: not authorized");
        wallet.addInternalInterestU(1e18);

        // user 可增加
        vm.prank(user);
        wallet.addInternalInterestU(5e18);
        assertEq(wallet.internalInterestU(), 5e18);

        // 扣除超过余额会失败
        vm.prank(user);
        vm.expectRevert("UserWallet: insufficient internal interest U");
        wallet.deductInternalInterestU(6e18);

        // 正常扣除
        vm.prank(user);
        wallet.deductInternalInterestU(2e18);
        assertEq(wallet.internalInterestU(), 3e18);
    }

    // ========= 7) 紧急提取（onlyOwner） =========
    function test_emergencyWithdraw_onlyOwner() public {
        // 给钱包一些 token
        eph.mint(address(wallet), 10e18);

        // 非 owner 不行
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, user));
        wallet.emergencyWithdraw(address(eph), 1e18, receiver);

        // owner 可以
        vm.prank(owner);
        wallet.emergencyWithdraw(address(eph), 1e18, receiver);
        assertEq(eph.balanceOf(receiver), 1e18);
    }

    // ========= 8) UUPS 升级（最小验证） =========
    function test_uups_upgrade_onlyOwner() public {
        // 部署一个新实现：增加 version() 方法
        UserWalletV2 v2 = new UserWalletV2();

        // 非 owner 不能升级
        vm.prank(user);
        vm.expectRevert(abi.encodeWithSelector(OWNABLE_UNAUTHORIZED_SELECTOR, user));
        wallet.upgradeToAndCall(address(v2), "");

        // owner 可以升级
        vm.prank(owner);
        wallet.upgradeToAndCall(address(v2), "");

        // 升级后可调用新函数
        assertEq(UserWalletV2(address(wallet)).version(), 2);
    }
}

/// @notice 测试用新版本实现：仅用于验证 UUPS 升级流程
contract UserWalletV2 is UserWallet {
    function version() external pure returns (uint256) {
        return 2;
    }
}


