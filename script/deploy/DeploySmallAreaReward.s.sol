// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {ERC1967Proxy} from "@openzeppelin/contracts/proxy/ERC1967/ERC1967Proxy.sol";
import {SmallAreaReward} from "../../src/reward/SmallAreaReward.sol";

/**
 * @title DeploySmallAreaReward
 * @notice 部署 SmallAreaReward 合约（小区业绩分配模块）
 * 
 * 使用方法：
 * forge script script/deploy/DeploySmallAreaReward.s.sol:DeploySmallAreaReward \
 *   --rpc-url https://data-seed-prebsc-1-s1.binance.org:8545 \
 *   --broadcast -vvvv
 */
contract DeploySmallAreaReward is Script {
    // BSC Testnet 部署地址（从 deployments.bsc_testnet.json 读取）
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署实现合约
        SmallAreaReward impl = new SmallAreaReward();
        console.log("SmallAreaReward Implementation:", address(impl));
        
        // 2. 部署代理合约
        bytes memory initData = abi.encodeWithSelector(
            SmallAreaReward.initialize.selector,
            deployer,                    // owner
            LCV_TOKEN,                   // lcvToken
            REWARD_DISTRIBUTOR,          // distributor
            ACCOUNT_MANAGER,             // accountManager
            ONCHAIN_REWARDS_CONTROLLER,  // controller
            BOND_CORE                    // bondCore
        );
        
        ERC1967Proxy proxy = new ERC1967Proxy(address(impl), initData);
        console.log("SmallAreaReward Proxy:", address(proxy));
        
        // 3. 设置 TimeConfig（测试网加速时间）
        SmallAreaReward sar = SmallAreaReward(address(proxy));
        sar.setTimeConfig(TIME_CONFIG);
        console.log("TimeConfig set to:", TIME_CONFIG);
        
        vm.stopBroadcast();
        
        console.log("");
        console.log("=== Deployment Complete ===");
        console.log("SmallAreaReward Proxy:", address(proxy));
        console.log("");
        console.log("Next steps:");
        console.log("1. Update deployments.bsc_testnet.json with SMALL_AREA_REWARD address");
        console.log("2. Call RewardDistributor.setSmallAreaReward(", address(proxy), ")");
    }
}
