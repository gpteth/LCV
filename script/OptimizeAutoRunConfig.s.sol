// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IInteractionContract {
    function setAutoConfig(
        uint256 rrMaxUsers,
        uint256 prMaxUsers,
        uint256 nrMaxHolders,
        uint256 releaseLimit,
        uint256 backDays
    ) external;
    
    function autoRRMaxUsers() external view returns (uint256);
    function autoPRMaxUsers() external view returns (uint256);
    function autoNRMaxHolders() external view returns (uint256);
    function autoReleaseLimit() external view returns (uint256);
    function autoBackDays() external view returns (uint256);
}

/**
 * @title OptimizeAutoRunConfig
 * @notice 优化 InteractionContract 的 autoRun 配置参数
 * 
 * 使用方法：
 * 1. 测试网配置（低 gas）：
 *    forge script script/OptimizeAutoRunConfig.s.sol:OptimizeAutoRunConfig \
 *      --sig "runTestnet()" --rpc-url $RPC_URL --broadcast
 * 
 * 2. 主网配置（平衡）：
 *    forge script script/OptimizeAutoRunConfig.s.sol:OptimizeAutoRunConfig \
 *      --sig "runMainnet()" --rpc-url $RPC_URL --broadcast
 * 
 * 3. 查看当前配置：
 *    forge script script/OptimizeAutoRunConfig.s.sol:OptimizeAutoRunConfig \
 *      --sig "viewConfig()" --rpc-url $RPC_URL
 */
contract OptimizeAutoRunConfig is Script {
    IInteractionContract public interactionContract;

    function setUp() public {
        address interactionAddr = vm.envAddress("INTERACTION_CONTRACT");
        interactionContract = IInteractionContract(interactionAddr);
    }

    /**
     * @notice 查看当前配置
     */
    function viewConfig() public view {
        console.log("=== Current Auto Run Configuration ===");
        console.log("");
        console.log("autoRRMaxUsers (Referral Reward):", interactionContract.autoRRMaxUsers());
        console.log("autoPRMaxUsers (Performance Reward):", interactionContract.autoPRMaxUsers());
        console.log("autoNRMaxHolders (Node Reward):", interactionContract.autoNRMaxHolders());
        console.log("autoReleaseLimit (Release batch size):", interactionContract.autoReleaseLimit());
        console.log("autoBackDays (Days to look back):", interactionContract.autoBackDays());
        console.log("");
    }

    /**
     * @notice 测试网配置（低 gas，快速测试）
     * 
     * 特点：
     * - 小批量处理（10/10/10）
     * - 小释放批次（20）
     * - 短回溯期（3天）
     * - 适合测试和开发
     */
    function runTestnet() public {
        console.log("=== Applying Testnet Configuration ===");
        console.log("");
        console.log("Target configuration:");
        console.log("  - autoRRMaxUsers: 10 (low gas)");
        console.log("  - autoPRMaxUsers: 10 (low gas)");
        console.log("  - autoNRMaxHolders: 10 (low gas)");
        console.log("  - autoReleaseLimit: 20 (small batches)");
        console.log("  - autoBackDays: 3 (short lookback)");
        console.log("");

        vm.startBroadcast();
        
        interactionContract.setAutoConfig(
            10,  // rrMaxUsers
            10,  // prMaxUsers
            10,  // nrMaxHolders
            20,  // releaseLimit
            3    // backDays
        );
        
        vm.stopBroadcast();
        
        console.log("Configuration updated successfully!");
        console.log("");
        viewConfig();
    }

    /**
     * @notice 主网配置（平衡 gas 和效率）
     * 
     * 特点：
     * - 中等批量处理（20/20/20）
     * - 中等释放批次（50）
     * - 标准回溯期（7天）
     * - 适合生产环境
     */
    function runMainnet() public {
        console.log("=== Applying Mainnet Configuration ===");
        console.log("");
        console.log("Target configuration:");
        console.log("  - autoRRMaxUsers: 20 (balanced)");
        console.log("  - autoPRMaxUsers: 20 (balanced)");
        console.log("  - autoNRMaxHolders: 20 (balanced)");
        console.log("  - autoReleaseLimit: 50 (medium batches)");
        console.log("  - autoBackDays: 7 (standard lookback)");
        console.log("");

        vm.startBroadcast();
        
        interactionContract.setAutoConfig(
            20,  // rrMaxUsers
            20,  // prMaxUsers
            20,  // nrMaxHolders
            50,  // releaseLimit
            7    // backDays
        );
        
        vm.stopBroadcast();
        
        console.log("Configuration updated successfully!");
        console.log("");
        viewConfig();
    }

    /**
     * @notice 高性能配置（高 gas，快速完成）
     * 
     * 特点：
     * - 大批量处理（50/50/50）
     * - 大释放批次（100）
     * - 长回溯期（14天）
     * - 适合 keeper 脚本或低 gas price 时期
     */
    function runHighPerformance() public {
        console.log("=== Applying High Performance Configuration ===");
        console.log("");
        console.log("Target configuration:");
        console.log("  - autoRRMaxUsers: 50 (high throughput)");
        console.log("  - autoPRMaxUsers: 50 (high throughput)");
        console.log("  - autoNRMaxHolders: 50 (high throughput)");
        console.log("  - autoReleaseLimit: 100 (large batches)");
        console.log("  - autoBackDays: 14 (long lookback)");
        console.log("");
        console.log("WARNING: This configuration may consume significant gas!");
        console.log("         Only use when gas price is low or via keeper scripts.");
        console.log("");

        vm.startBroadcast();
        
        interactionContract.setAutoConfig(
            50,   // rrMaxUsers
            50,   // prMaxUsers
            50,   // nrMaxHolders
            100,  // releaseLimit
            14    // backDays
        );
        
        vm.stopBroadcast();
        
        console.log("Configuration updated successfully!");
        console.log("");
        viewConfig();
    }

    /**
     * @notice 自定义配置
     */
    function runCustom(
        uint256 rrMaxUsers,
        uint256 prMaxUsers,
        uint256 nrMaxHolders,
        uint256 releaseLimit,
        uint256 backDays
    ) public {
        console.log("=== Applying Custom Configuration ===");
        console.log("");
        console.log("Target configuration:");
        console.log("  - autoRRMaxUsers:", rrMaxUsers);
        console.log("  - autoPRMaxUsers:", prMaxUsers);
        console.log("  - autoNRMaxHolders:", nrMaxHolders);
        console.log("  - autoReleaseLimit:", releaseLimit);
        console.log("  - autoBackDays:", backDays);
        console.log("");

        vm.startBroadcast();
        
        interactionContract.setAutoConfig(
            rrMaxUsers,
            prMaxUsers,
            nrMaxHolders,
            releaseLimit,
            backDays
        );
        
        vm.stopBroadcast();
        
        console.log("Configuration updated successfully!");
        console.log("");
        viewConfig();
    }
}
