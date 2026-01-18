// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface IInteractionContract {
    function currentDay() external view returns (uint256);
    function autoRun(uint256 maxOps) external;
    function autoRunForDay(uint256 day, uint256 maxOps) external;
    function dailyReinvestU(uint256 day) external view returns (uint256);
}

interface IRewardDistributor {
    function finalized(uint256 day) external view returns (bool);
    function dayAvailable(uint256 day) external view returns (uint256);
}

contract ManualSettlement is Script {
    function run() external {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        vm.startBroadcast(deployerPrivateKey);

        address interactionContract = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
        address rewardDistributor = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
        
        IInteractionContract ic = IInteractionContract(interactionContract);
        IRewardDistributor rd = IRewardDistributor(rewardDistributor);
        
        uint256 currentDay = ic.currentDay();
        console.log("Current day:", currentDay);
        
        if (currentDay > 0) {
            uint256 targetDay = currentDay - 1; // 处理昨天
            
            console.log("Processing day:", targetDay);
            console.log("Daily reinvest U:", ic.dailyReinvestU(targetDay));
            console.log("Day finalized:", rd.finalized(targetDay));
            console.log("Day available rewards:", rd.dayAvailable(targetDay));
            
            // 执行结算，最多30个操作
            console.log("Running settlement for day", targetDay);
            ic.autoRunForDay(targetDay, 30);
            
            console.log(unicode"✅ Settlement completed for day", targetDay);
        }

        vm.stopBroadcast();
    }
}