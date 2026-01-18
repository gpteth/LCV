// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IERC1967 {
    function implementation() external view returns (address);
}

contract CheckImpl is Script {
    address constant BOND_CORE_PROXY = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ORC_PROXY = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;

    function run() external view {
        console.log("========== Check Implementation Addresses ==========");
        
        // 读取 ERC1967 implementation slot
        // slot = keccak256("eip1967.proxy.implementation") - 1
        bytes32 implSlot = 0x360894a13ba1a3210667c828492db98dca3e2076cc3735a920a3ca505d382bbc;
        
        bytes32 bcImpl = vm.load(BOND_CORE_PROXY, implSlot);
        bytes32 orcImpl = vm.load(ORC_PROXY, implSlot);
        
        console.log("BondCore proxy:", BOND_CORE_PROXY);
        console.log("BondCore implementation:", address(uint160(uint256(bcImpl))));
        console.log("");
        console.log("OnchainRewardsController proxy:", ORC_PROXY);
        console.log("OnchainRewardsController implementation:", address(uint160(uint256(orcImpl))));
        
        console.log("");
        console.log("========== Check Complete ==========");
    }
}
