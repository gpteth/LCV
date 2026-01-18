// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {MockERC20} from "../../../test/mocks/MockERC20.sol";
import {MockOracleLCVUSDT} from "../../../test/mocks/MockOracleLCVUSDT.sol";
import {MockPancakeV2PairFull} from "../../../test/mocks/MockPancakeV2PairFull.sol";
import {MockPancakeV2Router} from "../../../test/mocks/MockPancakeV2Router.sol";
import {MockLCVTokenForIC} from "../../../src/mocks/MockLCVTokenForIC.sol";

import {InteractionContract} from "../../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../../src/reward/RewardDistributor.sol";
import {LiquidityManager} from "../../../src/liquidity/LiquidityManager.sol";

import {UserWallet} from "../../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../../src/account/UserWalletFactory.sol";
import {AccountManager} from "../../../src/account/AccountManager.sol";

import {BondPackages} from "../../../src/bond/BondPackages.sol";
import {BondCore} from "../../../src/bond/BondCore.sol";

import {OnchainRewardsController} from "../../../src/reward/OnchainRewardsController.sol";
import {ReferralReward} from "../../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../../src/reward/BombPool.sol";

/**
 * @notice Full B2 smoke step1:
 * - deploy mocks + core + B2 modules
 * - register alice/bob + (owner registers under alice as 2nd leg for PerformanceReward)
 * - mint EPH
 * - alice createBond(pkg0,300U) (so PR bonusBps != 0)
 * - owner (as a normal user) register under alice + createBond(pkg0,300U) (so alice smallAreaU > 0)
 * - bob createBond(pkg1,300U)
 * - writes ./testdata/fullb2_anvil_state.json
 */
contract FullB2_01_Setup is Script {
    struct Deployed {
        MockERC20 eph;
        MockLCVTokenForIC lcv;
        MockOracleLCVUSDT oracle;
        MockPancakeV2PairFull pair;
        MockPancakeV2Router router;
        InteractionContract ic;
        RewardDistributor rd;
        LiquidityManager lm;
        UserWallet impl;
        UserWalletFactory wf;
        AccountManager am;
        BondPackages bpkg;
        BondCore bc;
        OnchainRewardsController oc;
        ReferralReward rr;
        PerformanceReward pr;
        BombPool bomb;
    }

    function run() external {
        uint256 ownerPk = vm.envOr(
            "PRIVATE_KEY",
            uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80)
        );
        uint256 alicePk = vm.envOr(
            "ALICE_PRIVATE_KEY",
            uint256(0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d)
        );
        uint256 bobPk = vm.envOr(
            "BOB_PRIVATE_KEY",
            uint256(0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a)
        );
        address owner_ = vm.addr(ownerPk);
        address alice = vm.addr(alicePk);
        address bob = vm.addr(bobPk);
        address treasury = owner_;

        vm.startBroadcast(ownerPk);
        Deployed memory d = _deployAll(owner_, treasury);
        vm.stopBroadcast();

        // register + bonds
        vm.startBroadcast(alicePk);
        d.am.register(address(0));
        d.eph.mint(alice, 1_000e18);
        d.eph.approve(address(d.bc), type(uint256).max);
        uint256 bondAlice = d.bc.createBond(0, 300e18, false);
        vm.stopBroadcast();

        // 为了让 PerformanceReward 的 controller.smallAreaU(alice) > 0：
        // 需要 alice 至少有 2 个直推腿，并且两个腿都有 activeTotalU（有下单）。
        // 这里我们用 owner 充当第二条腿（仅用于 smoke 演示，不影响合约实际业务逻辑）。
        vm.startBroadcast(ownerPk);
        d.am.register(alice);
        d.eph.mint(owner_, 1_000e18);
        d.eph.approve(address(d.bc), type(uint256).max);
        uint256 bondOwnerLeg = d.bc.createBond(0, 300e18, false);
        vm.stopBroadcast();

        vm.startBroadcast(bobPk);
        d.am.register(alice);
        d.eph.mint(bob, 10_000e18);
        d.eph.approve(address(d.bc), type(uint256).max);
        uint256 bondBob = d.bc.createBond(1, 300e18, false);
        vm.stopBroadcast();

        address wAlice = d.am.getWallet(alice);
        address wOwnerLeg = d.am.getWallet(owner_);
        address wBob = d.am.getWallet(bob);

        console.log("owner:", owner_);
        console.log("alice:", alice);
        console.log("bob:", bob);
        console.log("walletAlice:", wAlice);
        console.log("walletOwnerLeg:", wOwnerLeg);
        console.log("walletBob:", wBob);
        console.log("bondAlice:", bondAlice);
        console.log("bondOwnerLeg:", bondOwnerLeg);
        console.log("bondBob:", bondBob);

        // write state json
        string memory obj = "s";
        vm.serializeAddress(obj, "owner", owner_);
        vm.serializeAddress(obj, "alice", alice);
        vm.serializeAddress(obj, "bob", bob);
        vm.serializeAddress(obj, "treasury", treasury);
        vm.serializeAddress(obj, "EPH", address(d.eph));
        vm.serializeAddress(obj, "LCV", address(d.lcv));
        vm.serializeAddress(obj, "oracle", address(d.oracle));
        vm.serializeAddress(obj, "pair", address(d.pair));
        vm.serializeAddress(obj, "router", address(d.router));
        vm.serializeAddress(obj, "ic", address(d.ic));
        vm.serializeAddress(obj, "rd", address(d.rd));
        vm.serializeAddress(obj, "lm", address(d.lm));
        vm.serializeAddress(obj, "wf", address(d.wf));
        vm.serializeAddress(obj, "am", address(d.am));
        vm.serializeAddress(obj, "bpkg", address(d.bpkg));
        vm.serializeAddress(obj, "bc", address(d.bc));
        vm.serializeAddress(obj, "oc", address(d.oc));
        vm.serializeAddress(obj, "rr", address(d.rr));
        vm.serializeAddress(obj, "pr", address(d.pr));
        vm.serializeAddress(obj, "bomb", address(d.bomb));
        vm.serializeAddress(obj, "walletAlice", wAlice);
        vm.serializeAddress(obj, "walletOwnerLeg", wOwnerLeg);
        vm.serializeAddress(obj, "walletBob", wBob);
        vm.serializeUint(obj, "bondAlice", bondAlice);
        vm.serializeUint(obj, "bondOwnerLeg", bondOwnerLeg);
        string memory out = vm.serializeUint(obj, "bondBob", bondBob);

        vm.writeJson(out, "./testdata/fullb2_anvil_state.json");
        console.log("Saved ./testdata/fullb2_anvil_state.json");
    }

    function _deployAll(address owner_, address treasury) internal returns (Deployed memory d) {
        d.eph = new MockERC20("EPH", "EPH");
        d.lcv = new MockLCVTokenForIC(owner_);
        d.oracle = new MockOracleLCVUSDT();
        d.oracle.setEPHPriceUSDT(1e18);
        d.oracle.setLCVPriceUSDT(1e18);

        d.pair = new MockPancakeV2PairFull(address(d.eph), address(d.lcv));
        d.router = new MockPancakeV2Router(address(d.pair));

        d.lcv.setPair(address(d.pair));
        d.lcv.setTaxReceivers(owner_, owner_);

        d.eph.mint(address(d.pair), 100_000e18);
        d.lcv.mint(address(d.pair), 100_000e18);
        d.pair.sync();

        d.ic = new InteractionContract();
        d.ic.initialize(owner_, address(d.eph), address(d.lcv), address(d.oracle), treasury, owner_);
        d.rd = new RewardDistributor();
        d.rd.initialize(owner_, address(d.lcv), address(d.ic));
        d.rd.setLPReceiver(owner_);
        d.rd.setDynamicTaxReceiver(owner_);
        d.ic.setRewardReceiver(address(d.rd));

        d.lm = new LiquidityManager();
        d.lm.initialize(owner_, address(d.lcv), address(d.eph), treasury, address(d.ic), address(d.router), address(d.pair));
        d.ic.setLiquidityManager(address(d.lm));

        d.lcv.mint(address(d.ic), 100e18);

        d.impl = new UserWallet();
        d.wf = new UserWalletFactory();
        d.wf.initialize(owner_, address(d.impl), address(d.eph), address(d.lcv), address(d.ic));
        d.wf.transferOwnership(owner_);
        d.am = new AccountManager();
        d.am.initialize(owner_, address(d.wf));
        d.am.transferOwnership(owner_);

        d.bpkg = new BondPackages();
        d.bpkg.initialize(owner_);
        d.bc = new BondCore();
        d.bc.initialize(owner_, address(d.am), address(d.bpkg), address(d.oracle), address(d.eph), address(d.ic));

        d.ic.setBondCore(address(d.bc));
        d.ic.setAuthorizedRecorder(address(d.bc), true);

        d.oc = new OnchainRewardsController();
        d.oc.initialize(owner_, address(d.am));
        d.oc.setBondCore(address(d.bc));
        d.bc.setRewardsController(address(d.oc));

        d.rr = new ReferralReward();
        d.rr.initialize(owner_, address(d.lcv), address(d.rd), address(d.am), address(d.oc));
        d.pr = new PerformanceReward();
        d.pr.initialize(owner_, address(d.lcv), address(d.rd), address(d.am), address(d.oc), address(d.bc));
        d.bomb = new BombPool();
        d.bomb.initialize(owner_, address(d.lcv), address(d.rd), address(d.am), address(d.oc));

        d.rd.setReferralReward(address(d.rr));
        d.rd.setPerformanceReward(address(d.pr));
        d.rd.setBombPool(address(d.bomb));

        d.ic.setRewardRecorder(address(d.rr), true);
        d.ic.setRewardRecorder(address(d.pr), true);
        d.ic.setRewardRecorder(address(d.bomb), true);
    }
}


