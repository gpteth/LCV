// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/core/PriceOracle.sol";

contract DeployNewPriceOracle is Script {
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);
        
        // 代币地址
        address EPH = 0xe473EEb9aB48644581D6Ef03Fb4a5954900369FB;
        address USDT = 0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1;
        address LCV = 0x36d4bD9b79fA9F4f337EB11a6879c4A8621A377a;
        
        // 新的 V3 池 (0.05% fee, 正确价格 1 EPH = 10 USDT)
        address NEW_EPH_USDT_POOL = 0x73bCd455EDDbC80161A5Dba1713da44FB421ba01;
        
        // LCV-EPH V2 对
        address LCV_EPH_PAIR = 0xa24723B713240e3e79A843A35DbCED7F7Bf8bf8A;
        
        console.log("=== Deploy New PriceOracle ===");
        console.log("Deployer:", deployer);
        console.log("EPH:", EPH);
        console.log("USDT:", USDT);
        console.log("LCV:", LCV);
        console.log("EPH-USDT Pool (0.05%):", NEW_EPH_USDT_POOL);
        console.log("LCV-EPH Pair:", LCV_EPH_PAIR);
        console.log("");
        
        vm.startBroadcast(privateKey);
        
        PriceOracle oracle = new PriceOracle(
            EPH,
            USDT,
            LCV,
            NEW_EPH_USDT_POOL,
            LCV_EPH_PAIR
        );
        
        vm.stopBroadcast();
        
        console.log("=== Deployment Complete ===");
        console.log("NEW PRICE_ORACLE:", address(oracle));
        console.log("");
        console.log("Testing price...");
        uint256 ephPrice = oracle.getEPHPriceUSDT();
        console.log("EPH Price:", ephPrice / 1e18, "USDT");
    }
}

