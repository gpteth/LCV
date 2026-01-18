// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

import {BondCore} from "../../../src/bond/BondCore.sol";
import {InteractionContract} from "../../../src/interaction/InteractionContract.sol";

/**
 * @notice Full B2 smoke step2:
 * - read ./testdata/fullb2_anvil_state.json
 * - bob reinvest(bondBob)
 * - write dayReinvest to json
 */
contract FullB2_02_Reinvest is Script {
    function run() external {
        uint256 bobPk = vm.envOr(
            "BOB_PRIVATE_KEY",
            uint256(0x5de4111afa1a4b94908f83103eb1f1706367c2e68ca870fc3fb9a804cdab365a)
        );

        string memory json = vm.readFile("./testdata/fullb2_anvil_state.json");
        address bcAddr = vm.parseJsonAddress(json, ".bc");
        address icAddr = vm.parseJsonAddress(json, ".ic");
        uint256 bondBob = vm.parseJsonUint(json, ".bondBob");

        // reinvest timestamp/day 由外部在运行脚本前通过 anvil rpc 设置（evm_setNextBlockTimestamp + evm_mine）
        uint256 dayReinvest = block.timestamp / 1 days;

        vm.startBroadcast(bobPk);
        BondCore(bcAddr).reinvest(bondBob, false);
        vm.stopBroadcast();

        console.log("dayReinvest:", dayReinvest);
        console.log("IC dailyReinvestU:", InteractionContract(icAddr).dailyReinvestU(dayReinvest));

        string memory obj = "s";
        // 保持原 json 字段不变，仅追加 dayReinvest
        // 这里简单做法：重新写一个新文件
        vm.serializeUint(obj, "dayReinvest", dayReinvest);
        string memory out = vm.serializeString(obj, "note", "append-only file for step2");
        vm.writeJson(out, "./testdata/fullb2_anvil_step2.json");
        console.log("Saved ./testdata/fullb2_anvil_step2.json");
    }
}


