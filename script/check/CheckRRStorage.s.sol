// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

contract CheckRRStorage is Script {
    address constant REFERRAL_REWARD_PROXY = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;

    function run() external view {
        console.log("========== Check ReferralReward Storage ==========");
        
        // 检查存储槽
        // slot 0: Initializable._initialized (uint8) + _initializing (bool)
        // slot 1: OwnableUpgradeable._owner
        // slot 2: LCV
        // slot 3: rewardDistributor
        // slot 4: accountManager
        // slot 5: controller
        
        bytes32 slot0 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(0)));
        bytes32 slot1 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(1)));
        bytes32 slot2 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(2)));
        bytes32 slot3 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(3)));
        bytes32 slot4 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(4)));
        bytes32 slot5 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(5)));
        bytes32 slot6 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(6)));
        bytes32 slot7 = vm.load(REFERRAL_REWARD_PROXY, bytes32(uint256(7)));
        
        console.log("slot0 (initialized):", uint256(slot0));
        console.log("slot1 (owner):", address(uint160(uint256(slot1))));
        console.log("slot2:", address(uint160(uint256(slot2))));
        console.log("slot3:", address(uint160(uint256(slot3))));
        console.log("slot4:", address(uint160(uint256(slot4))));
        console.log("slot5:", address(uint160(uint256(slot5))));
        console.log("slot6:", address(uint160(uint256(slot6))));
        console.log("slot7:", address(uint160(uint256(slot7))));
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
