// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../src/core/PriceOracleV2.sol";

contract DeployPriceOracleV2 is Script {
    function run() external {
        // BSC Testnet 配置
        address EPH = 0xBc1d2B5c745f168661Ea12C074c549F045134d75;
        address USDT = 0xFc812102969865C3C4C76f54720056718Dd4d5C9;
        address LCV = 0x391b06cFb428B929768746905650E09fbBaEd8CF;
        address EPH_USDT_PAIR = 0xdB9600C998a58479F29f8a5017C4A88F2EFd8BD7;
        address LCV_EPH_PAIR = 0x6380c10c98A633bdfC8f9E7DB4D41Af817804e88;

        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        
        vm.startBroadcast(deployerPrivateKey);
        
        PriceOracleV2 oracle = new PriceOracleV2(
            EPH,
            USDT,
            LCV,
            EPH_USDT_PAIR,
            LCV_EPH_PAIR
        );
        
        console.log("PriceOracleV2 deployed at:", address(oracle));
        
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

