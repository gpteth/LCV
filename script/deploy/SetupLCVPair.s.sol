// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface ILCVToken {
    function setPair(address pair) external;
    function setBuyEnabled(bool enabled) external;
    function pair() external view returns (address);
    function buyEnabled() external view returns (bool);
    function sellEnabled() external view returns (bool);
}

interface IRewardDistributor {
    function setLPReceiver(address receiver) external;
    function lpReceiver() external view returns (address);
}

/**
 * @notice 设置 LCV.setPair、RewardDistributor.setLPReceiver 并启用买入
 * 
 * 用法：
 *   LCV_TOKEN=0x... LCV_EPH_PAIR=0x... REWARD_DISTRIBUTOR=0x... PRIVATE_KEY=0x... \
 *   forge script script/deploy/SetupLCVPair.s.sol --rpc-url $RPC --broadcast --legacy
 */
contract SetupLCVPair is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address lcv = vm.envAddress("LCV_TOKEN");
        address pair = vm.envAddress("LCV_EPH_PAIR");
        address rewardDistributor = vm.envOr("REWARD_DISTRIBUTOR", address(0));

        vm.startBroadcast(pk);

        console.log("=== Setup LCV Pair ===");
        console.log("LCV:", lcv);
        console.log("Pair:", pair);

        ILCVToken(lcv).setPair(pair);
        console.log("  -> LCV.setPair done");

        ILCVToken(lcv).setBuyEnabled(true);
        console.log("  -> LCV.setBuyEnabled(true) done");

        // ⭐ 设置 RewardDistributor 的 LP 接收地址
        if (rewardDistributor != address(0)) {
            console.log("RewardDistributor:", rewardDistributor);
            IRewardDistributor(rewardDistributor).setLPReceiver(pair);
            console.log("  -> RD.setLPReceiver done");
        }

        vm.stopBroadcast();

        console.log("");
        console.log("=== Verify ===");
        console.log("LCV.pair:", ILCVToken(lcv).pair());
        console.log("LCV.buyEnabled:", ILCVToken(lcv).buyEnabled());
        console.log("LCV.sellEnabled:", ILCVToken(lcv).sellEnabled());
        if (rewardDistributor != address(0)) {
            console.log("RD.lpReceiver:", IRewardDistributor(rewardDistributor).lpReceiver());
        }
    }
}

