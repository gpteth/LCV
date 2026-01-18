// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";
import {ReferralReward} from "../../src/reward/ReferralReward.sol";

interface IReferralRewardAdmin {
    function upgradeToAndCall(address newImplementation, bytes memory data) external;
    function owner() external view returns (address);
    function LCV() external view returns (address);
    function rewardDistributor() external view returns (address);
    function accountManager() external view returns (address);
    function controller() external view returns (address);
    function timeConfig() external view returns (address);
    function bondCore() external view returns (address);
    function treasury() external view returns (address);
    
    function setTimeConfig(address tc) external;
    function setBondCore(address bc) external;
    function setTreasury(address t) external;
    function setController(address c) external;
    function setAccountManager(address am) external;
    function setRewardDistributor(address rd) external;
    
    function reinitialize(address owner_, address lcvToken, address distributor, address accountManager_, address controller_) external;
}

/**
 * @title UpgradeReferralReward
 * @notice 升级并重新初始化 ReferralReward 合约
 */
contract UpgradeReferralReward is Script {
    // BSC Testnet 部署地址
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant TREASURY = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("========== Upgrade ReferralReward ==========");
        console.log("Deployer:", deployer);
        console.log("");

        vm.startBroadcast(deployerPrivateKey);

        // 1. 部署新的实现合约（带 reinitialize 函数）
        console.log("1. Deploying new ReferralReward implementation...");
        ReferralReward newImpl = new ReferralReward();
        console.log("   New implementation:", address(newImpl));

        // 2. 准备 reinitialize 数据
        bytes memory initData = abi.encodeWithSelector(
            ReferralReward.reinitialize.selector,
            deployer,           // owner
            LCV_TOKEN,          // lcvToken
            REWARD_DISTRIBUTOR, // distributor
            ACCOUNT_MANAGER,    // accountManager
            ONCHAIN_REWARDS_CONTROLLER // controller
        );

        // 3. 升级并重新初始化
        console.log("2. Upgrading proxy with reinitialization...");
        IReferralRewardAdmin(REFERRAL_REWARD).upgradeToAndCall(address(newImpl), initData);
        console.log("   Upgrade complete");

        // 4. 设置额外配置
        console.log("3. Setting additional configurations...");
        IReferralRewardAdmin rr = IReferralRewardAdmin(REFERRAL_REWARD);
        
        rr.setTimeConfig(TIME_CONFIG);
        console.log("   timeConfig set to:", TIME_CONFIG);
        
        rr.setBondCore(BOND_CORE);
        console.log("   bondCore set to:", BOND_CORE);
        
        rr.setTreasury(TREASURY);
        console.log("   treasury set to:", TREASURY);

        vm.stopBroadcast();

        // 验证配置
        console.log("");
        console.log("========== Verification ==========");
        console.log("  owner:", rr.owner());
        console.log("  LCV:", rr.LCV());
        console.log("  rewardDistributor:", rr.rewardDistributor());
        console.log("  accountManager:", rr.accountManager());
        console.log("  controller:", rr.controller());
        console.log("  timeConfig:", rr.timeConfig());
        console.log("  bondCore:", rr.bondCore());
        console.log("  treasury:", rr.treasury());
        
        console.log("");
        console.log("========== Upgrade Complete ==========");
    }
}
