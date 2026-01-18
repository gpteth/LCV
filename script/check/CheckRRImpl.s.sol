// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

contract CheckRRImpl is Script {
    address constant REFERRAL_REWARD_PROXY = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;

    function run() external view {
        console.log("========== Check ReferralReward Implementation ==========");
        
        // 读取 ERC1967 implementation slot
        bytes32 implSlot = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
        bytes32 impl = vm.load(REFERRAL_REWARD_PROXY, implSlot);
        
        console.log("ReferralReward proxy:", REFERRAL_REWARD_PROXY);
        console.log("ReferralReward implementation:", address(uint160(uint256(impl))));
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
