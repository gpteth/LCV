// SPDX-License-Identifier: MIT
pragma solidity ^0.8.19;

import "forge-std/Script.sol";
import "../../src/tokens/LCVToken.sol";
import "../../src/tokens/USDTToken.sol";
import "../../src/tokens/EphyraToken.sol";

contract CheckMyBalances is Script {
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    
    function run() external view {
        LCVToken lcv = LCVToken(LCV_TOKEN);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        
        address user = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("=== Current Account Balance Check ===");
        console.log("Account Address:", user);
        console.log("LCV Balance:", lcv.balanceOf(user));
        console.log("USDT Balance:", usdt.balanceOf(user));
        console.log("EPH Balance:", eph.balanceOf(user));
        
        // Check LCV source details
        (uint256 otherLCV, uint256 dappLCV, uint256 dappCost) = lcv.getUserLCVSource(user);
        console.log("LCV Source Details:");
        console.log("  Other Source LCV:", otherLCV);
        console.log("  DAPP Source LCV:", dappLCV);
        console.log("  DAPP Cost (USDT):", dappCost);
        
        // Check tax exemption
        console.log("Tax Exempt:", lcv.taxExempt(user));
        console.log("Buy Enabled:", lcv.buyEnabled());
        console.log("Sell Enabled:", lcv.sellEnabled());
    }
}
