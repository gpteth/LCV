// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {PerformanceReward} from "../../../src/reward/PerformanceReward.sol";

/**
 * @notice Full B2 smoke step3b:
 * - 读取 ./testdata/fullb2_anvil_state.json + ./testdata/fullb2_anvil_step2.json
 * - alice 领取业绩（PerformanceReward）
 *
 * ✅ 重要：PerformanceReward 是“7天线性释放”，并且“满 24 小时才解锁第 1/7”
 * 所以运行本脚本前，你需要先把 Anvil 时间推进到：
 *   vestingStart(dayReinvest) + 1 days + 1
 * 否则会 revert("PR: nothing")。
 */
contract FullB2_03b_PerformanceClaim is Script {
    function run() external {
        uint256 alicePk = vm.envOr(
            "ALICE_PRIVATE_KEY",
            uint256(0x59c6995e998f97a5a0044966f0945389dc9e86dae88c7a8412f4603b6b78690d)
        );

        string memory s1 = vm.readFile("./testdata/fullb2_anvil_state.json");
        string memory s2 = vm.readFile("./testdata/fullb2_anvil_step2.json");

        uint256 dayReinvest = vm.parseJsonUint(s2, ".dayReinvest");
        address prAddr = vm.parseJsonAddress(s1, ".pr");
        address wAlice = vm.parseJsonAddress(s1, ".walletAlice");

        vm.startBroadcast(alicePk);
        PerformanceReward(prAddr).claim(dayReinvest, wAlice);
        vm.stopBroadcast();

        console.log("=== step3b (performance claim) done ===");
    }
}


