// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";

import {MockERC20} from "../../test/mocks/MockERC20.sol";
import {MockInteractionContract} from "../../test/mocks/MockInteractionContract.sol";

/**
 * @notice Milestone 2: UserWallet / UserWalletFactory 本地 anvil 部署 + 冒烟验证脚本
 *
 * 使用方式（本地 anvil 默认 31337）：
 * FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge script script/smoke/UserWalletFactorySmoke.s.sol:UserWalletFactorySmoke \
 *   --rpc-url http://127.0.0.1:8545 \
 *   --broadcast -vv
 *
 * 说明：
 * - 本脚本仅用于“本地验收流程”：
 *   1) 部署 MockERC20(EPH/LCV) + MockInteractionContract
 *   2) 部署 UserWallet 实现合约
 *   3) 部署 UserWalletFactory（owner=单签 A0）
 *   4) 创建钱包 + 做一次最小存取/授权验证
 *
 * - 使用 anvil 默认账户：
 *   A0(部署/Factory owner) = 0xf39f...
 *   A1(user1)             = 0x7099...
 *   A2(auth EOA)          = 0x3c44...
 *   A3(user2)             = 0x90f7...
 *   A4(user3)             = 0x15d3...
 */
contract UserWalletFactorySmoke is Script {
    // anvil 默认私钥（已公开的本地测试私钥，仅用于本地 smoke）
    uint256 internal constant PK0 =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant PK1 =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;
    uint256 internal constant PK2 =
        0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a;
    uint256 internal constant PK3 =
        0x7c852118294e51e653712a81e05800f419141751be58f605c371e15141b007a6;

    address internal constant A0 = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    address internal constant A1 = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;
    address internal constant A2 = 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC;
    address internal constant A3 = 0x90F79bf6EB2c4f870365E785982E1f101E93b906;
    address internal constant A4 = 0x15d34AAf54267DB7D7c367839AAf71A00a2C6A65;

    uint256 internal constant ONE = 1e18;

    function run() external {
        console.log("=== UserWalletFactory Smoke Test (anvil) ===");

        // 1) 用 A0 部署系统合约：MockERC20 / MockIC / UserWallet impl / Factory
        vm.startBroadcast(PK0);

        MockERC20 eph = new MockERC20("EPH", "EPH");
        MockERC20 lcv = new MockERC20("LCV", "LCV");
        MockInteractionContract mockIC = new MockInteractionContract(A0 /* rewardReceiver，占位即可 */);

        UserWallet impl = new UserWallet();
        UserWalletFactory factory = new UserWalletFactory();
        factory.initialize(A0, address(impl), address(eph), address(lcv), address(mockIC));

        console.log("EPH (mock) deployed:", address(eph));
        console.log("LCV (mock) deployed:", address(lcv));
        console.log("MockInteractionContract deployed:", address(mockIC));
        console.log("UserWallet impl deployed:", address(impl));
        console.log("UserWalletFactory deployed:", address(factory));
        console.log("Factory owner (single-sig):", factory.owner());

        vm.stopBroadcast();

        // 2) 任何人都能 createWallet，但钱包 owner 会被初始化为 factory.owner()
        vm.startBroadcast(PK1);
        address w1Addr = factory.createWallet(A1);
        vm.stopBroadcast();
        console.log("wallet(user1=A1) created:", w1Addr);

        // 3) 批量创建 user2/user3（并返回各自钱包地址）
        address[] memory users = new address[](3);
        users[0] = A1; // 已创建，会被跳过
        users[1] = A3;
        users[2] = A4;

        address[] memory wallets = factory.batchCreateWallets(users);
        console.log("batch wallets:", wallets[0], wallets[1], wallets[2]);

        // 4) 读钱包初始化参数（最重要：owner/user/代币/interaction）
        UserWallet w1 = UserWallet(payable(w1Addr));
        console.log("--- wallet(user1) state ---");
        console.log("wallet.owner():", w1.owner());
        console.log("wallet.user():", w1.user());
        console.log("wallet.EPH():", w1.EPH());
        console.log("wallet.LCV():", w1.LCV());
        console.log("wallet.interactionContract():", w1.interactionContract());

        // 5) 最小资金流验证：user1 存 EPH/LCV 到自己的钱包
        vm.startBroadcast(PK0);
        eph.mint(A1, 1000 * ONE);
        lcv.mint(A1, 1000 * ONE);
        vm.stopBroadcast();

        vm.startBroadcast(PK1);
        eph.approve(w1Addr, 200 * ONE);
        w1.depositEPH(200 * ONE);
        lcv.approve(w1Addr, 300 * ONE);
        w1.depositOtherLCV(300 * ONE);
        vm.stopBroadcast();

        console.log("--- after user deposits ---");
        console.log("wallet.EPH balance:", eph.balanceOf(w1Addr));
        console.log("wallet.LCV balance:", lcv.balanceOf(w1Addr));
        console.log("wallet.balanceOfEPH():", w1.balanceOfEPH());
        console.log("wallet.otherSourceLCVBalance():", w1.otherSourceLCVBalance());

        // 6) 授权验证：wallet owner(A0) 授权 A2，然后 A2 可以代存 EPH
        vm.startBroadcast(PK0);
        w1.addAuthorizedContract(A2);
        eph.mint(A2, 50 * ONE);
        vm.stopBroadcast();

        vm.startBroadcast(PK2);
        eph.approve(w1Addr, 50 * ONE);
        w1.depositEPH(50 * ONE);
        vm.stopBroadcast();

        console.log("--- after authorized deposit ---");
        console.log("wallet.EPH balance:", eph.balanceOf(w1Addr));
        console.log("wallet.balanceOfEPH():", w1.balanceOfEPH());

        // 7) 提现验证：user1 提现一部分 EPH 到 A1 自己（只做最小验证）
        vm.startBroadcast(PK1);
        w1.withdrawEPH(10 * ONE, A1);
        vm.stopBroadcast();

        console.log("--- after withdraw ---");
        console.log("wallet.EPH balance:", eph.balanceOf(w1Addr));
        console.log("user1 EPH balance:", eph.balanceOf(A1));

        console.log("=== Smoke Test End ===");
    }
}


