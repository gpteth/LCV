// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/core/PriceOracle.sol";

contract DeployPriceOracleV3 is Script {
    function run() external {
        // BSC Testnet 配置 (新部署 2026-01-07)
        address EPH = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
        address USDT = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
        address LCV = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
        
        // V3 池子（0.25% 手续费）
        address EPH_USDT_V3_POOL = 0xBaDc764a22b9d7007Da6b0D739E7B034518F5B8b;
        
        // V2 池子
        address LCV_EPH_V2_PAIR = 0xC8CFa96f4912349f20134658979923c73B92b705;

        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        
        vm.startBroadcast(deployerPrivateKey);
        
        PriceOracle oracle = new PriceOracle(
            EPH,
            USDT,
            LCV,
            EPH_USDT_V3_POOL,
            LCV_EPH_V2_PAIR
        );
        
        console.log("PriceOracle (V3) deployed at:", address(oracle));
        
        // 验证价格
        uint256 ephPrice = oracle.getEPHPriceUSDT();
        uint256 lcvPriceEPH = oracle.getLCVPriceEPH();
        uint256 lcvPriceUSDT = oracle.getLCVPriceUSDT();
        
        console.log("EPH Price (USDT):", ephPrice);
        console.log("LCV Price (EPH):", lcvPriceEPH);
        console.log("LCV Price (USDT):", lcvPriceUSDT);
        
        vm.stopBroadcast();
    }
}

