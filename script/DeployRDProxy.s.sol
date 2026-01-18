// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";

contract DeployRDProxy is Script {
    function run() external {
        address impl = 0x1541523c3e94bF2F864716021c741Cf26f1fEbd2;
        address owner = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
        address lcv = 0x4c0e8dE8C87f4A25e99Ca69AF8e0aC5E489AAE37;
        address ic = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;

        bytes memory initData = abi.encodeWithSignature(
            "initialize(address,address,address)",
            owner,
            lcv,
            ic
        );

        vm.startBroadcast();
        ERC1967Proxy proxy = new ERC1967Proxy(impl, initData);
        vm.stopBroadcast();

        console.log("RewardDistributor Proxy deployed to:", address(proxy));
    }
}

