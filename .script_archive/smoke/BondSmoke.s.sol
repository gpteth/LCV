// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

import {BondCore} from "../../src/bond/BondCore.sol";
import {BondPackages} from "../../src/bond/BondPackages.sol";
import {AccountManager} from "../../src/account/AccountManager.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";

import {MockERC20} from "../../test/mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../../test/mocks/MockOracleLCVUSDT.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";

/**
 * @notice 债券模块最小冒烟脚本（anvil）
 * - 部署 BondPackages + BondCore
 * - 注册用户创建 UserWallet
 * - 用 internalInterestU 下单（useInternal=true）
 * - 输出 bondId 与地址（领取需要在 anvil 上手动推进时间后再执行）
 */
contract BondSmoke is Script {
    uint256 internal constant PK0 =
        0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80;
    uint256 internal constant PK1 =
        0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d;

    address internal constant A0 = 0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266;
    address internal constant A1 = 0x70997970C51812dc3A010C7d01b50e0d17dc79C8;

    uint256 internal constant ONE = 1e18;

    function run() external {
        console.log("=== Bond Smoke Test (anvil) ===");

        vm.startBroadcast(PK0);

        MockERC20 eph = new MockERC20("EPH", "EPH");
        MockERC20 lcv = new MockERC20("LCV", "LCV");
        MockOracleLCVUSDT oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18); // 1U -> 1EPH
        oracle.setLCVPriceUSDT(1e18);

        InteractionContract ic = new InteractionContract();
        ic.initialize(A0, address(eph), address(lcv), address(oracle), A0, A0);

        UserWallet impl = new UserWallet();
        UserWalletFactory factory = new UserWalletFactory();
        factory.initialize(A0, address(impl), address(eph), address(lcv), address(ic));
        AccountManager am = new AccountManager();
        am.initialize(A0, address(factory));

        BondPackages packages = new BondPackages();
        packages.initialize(A0);
        BondCore core = new BondCore();
        core.initialize(A0, address(am), address(packages), address(oracle), address(eph), address(ic));

        ic.setAuthorizedRecorder(address(core), true);
        ic.setBondCore(address(core));

        // Step2：给 InteractionContract 足够 EPH 作为“兑付池”
        eph.mint(address(ic), 1_000_000e18);

        console.log("EPH(mock):", address(eph));
        console.log("Oracle(mock):", address(oracle));
        console.log("InteractionContract:", address(ic));
        console.log("AccountManager:", address(am));
        console.log("BondPackages:", address(packages));
        console.log("BondCore:", address(core));

        vm.stopBroadcast();

        // user 注册，拿到 wallet
        vm.startBroadcast(PK1);
        address wallet = am.register(address(0));
        vm.stopBroadcast();

        console.log("user:", A1);
        console.log("user wallet:", wallet);

        // 由 wallet owner（factory owner=PK0 的 A0）授权 BondCore，并“发放内部收益U”
        vm.startBroadcast(PK0);
        UserWallet(payable(wallet)).addAuthorizedContract(address(core));
        UserWallet(payable(wallet)).addAuthorizedContract(A0);
        UserWallet(payable(wallet)).addInternalInterestU(1000e18);
        vm.stopBroadcast();

        // user 下单 30天套餐：300U（useInternal=true），用于演示 Day10 复投并记账 dailyReinvestU
        vm.startBroadcast(PK1);
        uint256 bondId = core.createBond(1, 300e18, true);
        console.log("bondId:", bondId);
        vm.stopBroadcast();

        // 说明：复投需要到 Day10（阶段边界），且 broadcast 脚本无法 warp
        console.log("NOTE: To demonstrate Step1, advance anvil time to +10 days and call BondCore.reinvest(bondId).");
        console.log("      Then you can read InteractionContract.dailyReinvestU(day) to verify it increased by reinvestU.");

        console.log("NOTE: To claim, advance anvil time via evm_increaseTime + evm_mine, then run BondClaimSmoke.");

        console.log("=== Smoke Test End ===");
    }
}


