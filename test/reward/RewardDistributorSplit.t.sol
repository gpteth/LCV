// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Test} from "forge-std/Test.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";
import {EphyraToken} from "../../src/tokens/EphyraToken.sol";
import {LCVToken} from "../../src/tokens/LCVToken.sol";
import {InteractionContract} from "../../src/interaction/InteractionContract.sol";
import {MockOracleLCVUSDT} from "../mocks/MockOracleLCVUSDT.sol";
import {UserWallet} from "../../src/account/UserWallet.sol";
import {UserWalletFactory} from "../../src/account/UserWalletFactory.sol";

contract RewardDistributorSplitTest is Test {
    address owner = makeAddr("owner");
    address ephMgmt = makeAddr("ephMgmt");
    address liquidityReceiver = makeAddr("liquidityReceiver");
    address initialInteraction = makeAddr("initialInteraction");
    address treasury = makeAddr("treasury");

    EphyraToken eph;
    LCVToken lcv;
    MockOracleLCVUSDT oracle;
    InteractionContract ic;
    RewardDistributor rd;

    UserWalletFactory factory;
    address user1 = makeAddr("user1");
    address wallet1;

    function setUp() public {
        eph = new EphyraToken("Ephyra Token", "EPH");
        lcv = new LCVToken();
        lcv.initialize(owner, liquidityReceiver);
        vm.prank(owner);
        lcv.setInteractionContract(initialInteraction);
        vm.prank(liquidityReceiver);
        lcv.transfer(initialInteraction, 1_000_000e18);

        oracle = new MockOracleLCVUSDT();
        oracle.setEPHPriceUSDT(1e18);
        oracle.setLCVPriceUSDT(1e18);

        ic = new InteractionContract();
        ic.initialize(owner, address(eph), address(lcv), address(oracle), treasury, makeAddr("tempReceiver"));

        rd = new RewardDistributor();
        rd.initialize(owner, address(lcv), address(ic));
        vm.prank(owner);
        rd.setLPReceiver(makeAddr("lpReceiver"));
        vm.prank(owner);
        rd.setDynamicTaxReceiver(makeAddr("dynamicTaxReceiver"));

        // 关键：把 InteractionContract 的 rewardReceiver 指向 RewardDistributor，
        // 否则 UserWallet.recordDappLCV 不会信任 RewardDistributor（只信任 IC 或 IC.rewardReceiver）
        vm.prank(owner);
        ic.setRewardReceiver(address(rd));

        // wallet
        factory = new UserWalletFactory();
        factory.initialize(owner, address(new UserWallet()), address(eph), address(lcv), address(ic));
        vm.prank(owner);
        wallet1 = factory.createWallet(user1);
    }

    function test_finalizeDay_splits_to_100_percent_and_updates_available() public {
        uint256 day = 7;
        uint256 total = 1000e18;

        // 模拟 InteractionContract 已把奖励 LCV 转入 rd
        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), total);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, total, 2e18);

        vm.prank(owner);
        rd.finalizeDay(day);

        // LP 15% + 税 7% 直接转出，因此 dayAvailable = total - 22%
        assertEq(rd.dayAvailable(day), total - (total * 2200) / 10_000, "dayAvailable should exclude LP+tax");

        uint256 ns = rd.kindAvailable(day, RewardDistributor.RewardKind.NodeSmall);
        uint256 nb = rd.kindAvailable(day, RewardDistributor.RewardKind.NodeBig);
        uint256 rdirect = rd.kindAvailable(day, RewardDistributor.RewardKind.RefDirect);
        uint256 rindirect = rd.kindAvailable(day, RewardDistributor.RewardKind.RefIndirect);
        uint256 bomb = rd.kindAvailable(day, RewardDistributor.RewardKind.Bomb);
        uint256 team = rd.kindAvailable(day, RewardDistributor.RewardKind.Team);

        // bucket 合计应等于 dayAvailable
        assertEq(ns + nb + rdirect + rindirect + bomb + team, rd.dayAvailable(day), "buckets sum mismatch");
    }

    function test_batchDistribute_team_records_dapp_in_wallet() public {
        uint256 day = 8;
        uint256 total = 100e18;

        vm.prank(liquidityReceiver);
        lcv.transfer(address(rd), total);
        vm.prank(address(ic));
        rd.notifyDailyRewards(day, total, 1e18);

        vm.prank(owner);
        rd.finalizeDay(day);

        uint256 teamAvail = rd.kindAvailable(day, RewardDistributor.RewardKind.Team);

        address[] memory wallets = new address[](1);
        wallets[0] = wallet1;
        uint256[] memory amounts = new uint256[](1);
        amounts[0] = teamAvail;

        vm.prank(owner);
        rd.batchDistribute(day, RewardDistributor.RewardKind.Team, wallets, amounts);

        assertEq(lcv.balanceOf(wallet1), teamAvail, "wallet should receive team LCV");
        assertEq(UserWallet(payable(wallet1)).dappSourceLCVBalance(), teamAvail, "wallet should record dapp balance");
    }
}


