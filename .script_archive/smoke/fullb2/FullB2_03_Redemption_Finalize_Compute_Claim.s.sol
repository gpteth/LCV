// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {InteractionContract} from "../../../src/interaction/InteractionContract.sol";
import {RewardDistributor} from "../../../src/reward/RewardDistributor.sol";
import {ReferralReward} from "../../../src/reward/ReferralReward.sol";
import {PerformanceReward} from "../../../src/reward/PerformanceReward.sol";
import {BombPool} from "../../../src/reward/BombPool.sol";

/**
 * @notice Full B2 smoke step3:
 * - read ./testdata/fullb2_anvil_state.json + ./testdata/fullb2_anvil_step2.json
 * - owner: triggerDailyRedemption(dayReinvest) + finalizeDay(dayReinvest) + compute (rr/pr/bomb)
 * - alice: claim referral(kind=2) + performance
 * - bob: claim bomb
 */
contract FullB2_03_Redemption_Finalize_Compute_Claim is Script {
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

        string memory s1 = vm.readFile("./testdata/fullb2_anvil_state.json");
        string memory s2 = vm.readFile("./testdata/fullb2_anvil_step2.json");

        uint256 dayReinvest = vm.parseJsonUint(s2, ".dayReinvest");

        address icAddr = vm.parseJsonAddress(s1, ".ic");
        address rdAddr = vm.parseJsonAddress(s1, ".rd");
        address rrAddr = vm.parseJsonAddress(s1, ".rr");
        address prAddr = vm.parseJsonAddress(s1, ".pr");
        address bombAddr = vm.parseJsonAddress(s1, ".bomb");
        address wAlice = vm.parseJsonAddress(s1, ".walletAlice");
        address wBob = vm.parseJsonAddress(s1, ".walletBob");
        uint256 payoutDay = dayReinvest + 1;

        // redemption/finalize/compute（owner）
        vm.startBroadcast(ownerPk);
        InteractionContract(icAddr).triggerDailyRedemption(dayReinvest);
        RewardDistributor(rdAddr).finalizeDay(dayReinvest);
        ReferralReward(rrAddr).computeDay(dayReinvest, 100);
        PerformanceReward(prAddr).computeWeights(dayReinvest, 100);
        PerformanceReward(prAddr).distributePending(dayReinvest, 100);

        // BombPool（严格规则）：用 owner 直接记录一笔 bob 的 1000U 下单，再按 14/18/24 结算
        vm.warp(payoutDay * 1 days + 10 hours);
        BombPool(bombAddr).recordOrder(vm.addr(bobPk), 1000e18);

        vm.warp(payoutDay * 1 days + 14 hours);
        BombPool(bombAddr).settleAt14(payoutDay);
        vm.warp(payoutDay * 1 days + 18 hours);
        BombPool(bombAddr).settleAt18(payoutDay);
        vm.warp(payoutDay * 1 days + 24 hours);
        BombPool(bombAddr).settleMinute(payoutDay);
        vm.stopBroadcast();

        // claim（alice）
        vm.startBroadcast(alicePk);
        ReferralReward(rrAddr).claim(dayReinvest, 2, wAlice);
        vm.stopBroadcast();

        // claim（bob）
        vm.startBroadcast(bobPk);
        BombPool(bombAddr).claim(payoutDay, wBob);
        vm.stopBroadcast();

        console.log("=== step3 done ===");
    }
}


