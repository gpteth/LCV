// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface IRewardDistributor {
    function setSmallAreaReward(address module) external;
    function smallAreaReward() external view returns (address);
}

/**
 * @title ConfigureSmallAreaReward
 * @notice 配置 RewardDistributor 使用 SmallAreaReward
 * 
 * 使用方法：
 * forge script script/deploy/ConfigureSmallAreaReward.s.sol:ConfigureSmallAreaReward \
 *   --rpc-url https://bsc-testnet-rpc.publicnode.com \
 *   --broadcast -vvvv
 */
contract ConfigureSmallAreaReward is Script {
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;

    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("Deployer:", deployer);
        console.log("Chain ID:", block.chainid);
        
        IRewardDistributor rd = IRewardDistributor(REWARD_DISTRIBUTOR);
        
        // 检查当前配置
        address currentSAR = rd.smallAreaReward();
        console.log("Current SmallAreaReward:", currentSAR);
        
        vm.startBroadcast(deployerPrivateKey);
        
        // 设置 SmallAreaReward
        rd.setSmallAreaReward(SMALL_AREA_REWARD);
        console.log("SmallAreaReward set to:", SMALL_AREA_REWARD);
        
        vm.stopBroadcast();
        
        // 验证配置
        address newSAR = rd.smallAreaReward();
        console.log("New SmallAreaReward:", newSAR);
        require(newSAR == SMALL_AREA_REWARD, "Configuration failed");
        
        console.log("");
        console.log("=== Configuration Complete ===");
    }
}
