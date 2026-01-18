// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import {BombPool} from "../../src/reward/BombPool.sol";
import {RewardDistributor} from "../../src/reward/RewardDistributor.sol";

/**
 * @notice 仅部署新的 BombPool 合约（包含 getUserSegmentPrize 接口）
 * @dev 从 deployments.json 读取依赖合约地址，部署新合约后更新 RewardDistributor
 */
contract DeployBombPoolUpdate is Script {
    function run() external {
        // 从环境变量读取部署者私钥（或使用默认 anvil 账户）
        uint256 pk = vm.envOr("PRIVATE_KEY", uint256(0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80));
        
        // 从 deployments.json 读取依赖合约地址（chain 31337 = 8558）
        address lcv = vm.envAddress("LCV_TOKEN");
        address rd = vm.envAddress("REWARD_DISTRIBUTOR");
        address am = vm.envAddress("ACCOUNT_MANAGER");
        address oc = vm.envAddress("ONCHAIN_REWARDS_CONTROLLER");
        address owner = vm.envOr("OWNER", address(0xf39Fd6e51aad88F6F4ce6aB8827279cffFb92266)); // anvil default

        require(lcv != address(0), "LCV_TOKEN not set");
        require(rd != address(0), "REWARD_DISTRIBUTOR not set");
        require(am != address(0), "ACCOUNT_MANAGER not set");
        require(oc != address(0), "ONCHAIN_REWARDS_CONTROLLER not set");

        vm.startBroadcast(pk);

        // 部署新的 BombPool（升级版：initialize）
        BombPool newBomb = new BombPool();
        newBomb.initialize(owner, lcv, rd, am, oc);
        console.log("New BombPool deployed at:", address(newBomb));

        // 更新 RewardDistributor 的 bombPool 地址（如果合约存在）
        try RewardDistributor(payable(rd)).setBombPool(address(newBomb)) {
            console.log("RewardDistributor.setBombPool updated to:", address(newBomb));
        } catch {
            console.log("Warning: RewardDistributor not found or update failed, please update manually");
        }

        vm.stopBroadcast();

        // Output new address (manually update deployments.json)
        console.log("\n=== Update deployments.json ===");
        console.log("BombPool:", address(newBomb));
    }
}

