// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "../../src/bond/BondCore.sol";
import "../../src/tokens/USDTToken.sol";
import "../../src/tokens/EphyraToken.sol";
import "../../src/tokens/LCVToken.sol";
import "../../src/core/TimeConfig.sol";
import "../../src/interaction/InteractionContract.sol";
import "../../src/reward/RewardDistributor.sol";
import "../../src/account/AccountManager.sol";

contract CompleteCreateBondTest is Script {
    // BSC 测试网地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant USDT_TOKEN = 0xeF12Fd6a96cc8e46a9Fc4FCcB826808C781606A6;
    address constant EPH_TOKEN = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    
    // 拥有代币的地址
    address constant LCV_OWNER = 0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E;
    
    function run() external {
        vm.startBroadcast();
        
        BondCore bondCore = BondCore(BOND_CORE);
        USDTToken usdt = USDTToken(USDT_TOKEN);
        EphyraToken eph = EphyraToken(EPH_TOKEN);
        LCVToken lcv = LCVToken(LCV_TOKEN);
        TimeConfig tc = TimeConfig(TIME_CONFIG);
        InteractionContract ic = InteractionContract(INTERACTION_CONTRACT);
        RewardDistributor rd = RewardDistributor(REWARD_DISTRIBUTOR);
        AccountManager am = AccountManager(ACCOUNT_MANAGER);
        
        address user = msg.sender;
        uint256 currentDay = tc.getCurrentDay();
        
        
        
        // 步骤1：检查用户是否已注册
        bool isRegistered = am.isRegistered(user);
        if (!isRegistered) {
            am.register(address(0)); // 无推荐人注册
        }
        
        // 步骤2：获取测试代币
        // 从 LCV Owner 获取一些 USDT（如果 owner 有的话）
        uint256 usdtBalance = usdt.balanceOf(user);
        if (usdtBalance < 100e6) {
            return;
        }
        
        // 获取一些 EPH（从 LCV Owner）
        uint256 ephBalance = eph.balanceOf(user);
        if (ephBalance < 1000e18) {
            return;
        }
        
        // 步骤3：检查奖励系统状态
        uint256 dayPriceU = rd.dayPriceU(currentDay);
        
        // 步骤4：如果奖励系统未初始化，提供初始化指令
        if (dayPriceU == 0) {
            return;
        }
        
        // 步骤5：如果有足够的代币，尝试创建债券
        if (usdtBalance >= 100e6 && ephBalance >= 100e18) {
            // 授权 EPH 给 BondCore
            uint256 ephAllowance = eph.allowance(user, BOND_CORE);
            if (ephAllowance < 1000e18) {
                eph.approve(BOND_CORE, type(uint256).max);
            }
            
            // 创建债券
            uint8 packageId = 30; // 30天套餐
            uint256 bondAmount = 100e6; // 100 USDT
            
            try bondCore.createBond(packageId, bondAmount, false) returns (uint256) {
            } catch {
            }
        }
        
        vm.stopBroadcast();
    }
}
