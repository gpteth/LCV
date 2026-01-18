// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function rewardsController() external view returns (address);
    function interactionContract() external view returns (address);
    function bombPool() external view returns (address);
}

interface IOnchainRewardsController {
    function bondCore() external view returns (address);
    function accountManager() external view returns (address);
    function timeConfig() external view returns (address);
}

interface IInteractionContract {
    function rewardReceiver() external view returns (address);
    function authorizedRecorders(address) external view returns (bool);
    function timeConfig() external view returns (address);
}

interface IRewardDistributor {
    function referralReward() external view returns (address);
    function performanceReward() external view returns (address);
    function nodeReward() external view returns (address);
    function bombPool() external view returns (address);
    function lpReceiver() external view returns (address);
    function dynamicTaxReceiver() external view returns (address);
    function interactionContract() external view returns (address);
}

interface IReferralReward {
    function bondCore() external view returns (address);
    function treasury() external view returns (address);
    function controller() external view returns (address);
    function accountManager() external view returns (address);
    function rewardDistributor() external view returns (address);
    function timeConfig() external view returns (address);
}

interface IPerformanceReward {
    function controller() external view returns (address);
    function accountManager() external view returns (address);
    function timeConfig() external view returns (address);
}

interface INodeReward {
    function nodeManager() external view returns (address);
    function timeConfig() external view returns (address);
}

interface IBombPool {
    function bondCore() external view returns (address);
    function timeConfig() external view returns (address);
}

/**
 * @title CheckReinvestRewardConfig
 * @notice 检查复投动态奖励相关的配置是否正确
 * 
 * 运行命令：
 * forge script script/CheckReinvestRewardConfig.s.sol --rpc-url bsc_testnet -vvv
 */
contract CheckReinvestRewardConfig is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ONCHAIN_REWARDS_CONTROLLER = 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant TIME_CONFIG = 0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4;
    address constant TREASURY = 0xA943eEcC6B2C6499c8D68596964dA2a601Fb0402;

    function run() external view {
        console.log("========== Checking Reinvest Reward Configuration ==========");
        console.log("");

        // 1. 检查 BondCore 配置
        console.log("1. BondCore Configuration:");
        IBondCore bondCore = IBondCore(BOND_CORE);
        
        address rcAddr = bondCore.rewardsController();
        console.log("   rewardsController:", rcAddr);
        if (rcAddr == address(0)) {
            console.log("   [ERROR] rewardsController is NOT SET!");
        } else if (rcAddr != ONCHAIN_REWARDS_CONTROLLER) {
            console.log("   [WARNING] rewardsController mismatch! Expected:", ONCHAIN_REWARDS_CONTROLLER);
        } else {
            console.log("   [OK] rewardsController is correctly set");
        }

        address icAddr = bondCore.interactionContract();
        console.log("   interactionContract:", icAddr);
        if (icAddr != INTERACTION_CONTRACT) {
            console.log("   [WARNING] interactionContract mismatch!");
        } else {
            console.log("   [OK] interactionContract is correctly set");
        }

        address bpAddr = bondCore.bombPool();
        console.log("   bombPool:", bpAddr);
        console.log("");

        // 2. 检查 OnchainRewardsController 配置
        console.log("2. OnchainRewardsController Configuration:");
        IOnchainRewardsController orc = IOnchainRewardsController(ONCHAIN_REWARDS_CONTROLLER);
        
        address orcBondCore = orc.bondCore();
        console.log("   bondCore:", orcBondCore);
        if (orcBondCore == address(0)) {
            console.log("   [ERROR] bondCore is NOT SET!");
        } else if (orcBondCore != BOND_CORE) {
            console.log("   [WARNING] bondCore mismatch! Expected:", BOND_CORE);
        } else {
            console.log("   [OK] bondCore is correctly set");
        }

        address orcAM = orc.accountManager();
        console.log("   accountManager:", orcAM);
        if (orcAM != ACCOUNT_MANAGER) {
            console.log("   [WARNING] accountManager mismatch!");
        } else {
            console.log("   [OK] accountManager is correctly set");
        }

        address orcTC = orc.timeConfig();
        console.log("   timeConfig:", orcTC);
        console.log("");

        // 3. 检查 InteractionContract 配置
        console.log("3. InteractionContract Configuration:");
        IInteractionContract ic = IInteractionContract(INTERACTION_CONTRACT);
        
        address rrAddr = ic.rewardReceiver();
        console.log("   rewardReceiver:", rrAddr);
        if (rrAddr == address(0)) {
            console.log("   [ERROR] rewardReceiver is NOT SET!");
        } else if (rrAddr != REWARD_DISTRIBUTOR) {
            console.log("   [WARNING] rewardReceiver mismatch! Expected:", REWARD_DISTRIBUTOR);
        } else {
            console.log("   [OK] rewardReceiver is correctly set");
        }

        bool bcAuthorized = ic.authorizedRecorders(BOND_CORE);
        console.log("   BondCore authorized as recorder:", bcAuthorized);
        if (!bcAuthorized) {
            console.log("   [ERROR] BondCore is NOT authorized as recorder!");
        } else {
            console.log("   [OK] BondCore is authorized as recorder");
        }

        address icTC = ic.timeConfig();
        console.log("   timeConfig:", icTC);
        console.log("");

        // 4. 检查 RewardDistributor 配置
        console.log("4. RewardDistributor Configuration:");
        IRewardDistributor rd = IRewardDistributor(REWARD_DISTRIBUTOR);
        
        address rdRR = rd.referralReward();
        console.log("   referralReward:", rdRR);
        if (rdRR == address(0)) {
            console.log("   [ERROR] referralReward is NOT SET!");
        } else if (rdRR != REFERRAL_REWARD) {
            console.log("   [WARNING] referralReward mismatch!");
        } else {
            console.log("   [OK] referralReward is correctly set");
        }

        address rdPR = rd.performanceReward();
        console.log("   performanceReward:", rdPR);
        if (rdPR == address(0)) {
            console.log("   [ERROR] performanceReward is NOT SET!");
        } else if (rdPR != PERFORMANCE_REWARD) {
            console.log("   [WARNING] performanceReward mismatch!");
        } else {
            console.log("   [OK] performanceReward is correctly set");
        }

        address rdNR = rd.nodeReward();
        console.log("   nodeReward:", rdNR);
        if (rdNR == address(0)) {
            console.log("   [ERROR] nodeReward is NOT SET!");
        } else if (rdNR != NODE_REWARD) {
            console.log("   [WARNING] nodeReward mismatch!");
        } else {
            console.log("   [OK] nodeReward is correctly set");
        }

        address rdBP = rd.bombPool();
        console.log("   bombPool:", rdBP);
        if (rdBP == address(0)) {
            console.log("   [WARNING] bombPool is NOT SET (optional)");
        } else if (rdBP != BOMB_POOL) {
            console.log("   [WARNING] bombPool mismatch!");
        } else {
            console.log("   [OK] bombPool is correctly set");
        }

        address rdLP = rd.lpReceiver();
        console.log("   lpReceiver:", rdLP);
        if (rdLP == address(0)) {
            console.log("   [ERROR] lpReceiver is NOT SET!");
        }

        address rdTax = rd.dynamicTaxReceiver();
        console.log("   dynamicTaxReceiver:", rdTax);
        if (rdTax == address(0)) {
            console.log("   [ERROR] dynamicTaxReceiver is NOT SET!");
        }

        address rdIC = rd.interactionContract();
        console.log("   interactionContract:", rdIC);
        if (rdIC != INTERACTION_CONTRACT) {
            console.log("   [WARNING] interactionContract mismatch!");
        }
        console.log("");

        // 5. 检查 ReferralReward 配置
        console.log("5. ReferralReward Configuration:");
        IReferralReward rr = IReferralReward(REFERRAL_REWARD);
        
        address rrBC = rr.bondCore();
        console.log("   bondCore:", rrBC);
        if (rrBC == address(0)) {
            console.log("   [ERROR] bondCore is NOT SET! (needed for active bond check)");
        } else if (rrBC != BOND_CORE) {
            console.log("   [WARNING] bondCore mismatch!");
        } else {
            console.log("   [OK] bondCore is correctly set");
        }

        address rrTreasury = rr.treasury();
        console.log("   treasury:", rrTreasury);
        if (rrTreasury == address(0)) {
            console.log("   [WARNING] treasury is NOT SET (rewards for inactive referrers will be lost)");
        } else {
            console.log("   [OK] treasury is set");
        }

        address rrController = rr.controller();
        console.log("   controller:", rrController);
        if (rrController != ONCHAIN_REWARDS_CONTROLLER) {
            console.log("   [WARNING] controller mismatch!");
        } else {
            console.log("   [OK] controller is correctly set");
        }

        address rrAM = rr.accountManager();
        console.log("   accountManager:", rrAM);
        if (rrAM != ACCOUNT_MANAGER) {
            console.log("   [WARNING] accountManager mismatch!");
        } else {
            console.log("   [OK] accountManager is correctly set");
        }

        address rrRD = rr.rewardDistributor();
        console.log("   rewardDistributor:", rrRD);
        if (rrRD != REWARD_DISTRIBUTOR) {
            console.log("   [WARNING] rewardDistributor mismatch!");
        } else {
            console.log("   [OK] rewardDistributor is correctly set");
        }

        address rrTC = rr.timeConfig();
        console.log("   timeConfig:", rrTC);
        console.log("");

        // 6. 检查 PerformanceReward 配置
        console.log("6. PerformanceReward Configuration:");
        IPerformanceReward pr = IPerformanceReward(PERFORMANCE_REWARD);
        
        address prController = pr.controller();
        console.log("   controller:", prController);
        if (prController != ONCHAIN_REWARDS_CONTROLLER) {
            console.log("   [WARNING] controller mismatch!");
        } else {
            console.log("   [OK] controller is correctly set");
        }

        address prAM = pr.accountManager();
        console.log("   accountManager:", prAM);

        address prTC = pr.timeConfig();
        console.log("   timeConfig:", prTC);
        console.log("");

        // 7. 检查 NodeReward 配置
        console.log("7. NodeReward Configuration:");
        INodeReward nr = INodeReward(NODE_REWARD);
        
        address nrNM = nr.nodeManager();
        console.log("   nodeManager:", nrNM);

        address nrTC = nr.timeConfig();
        console.log("   timeConfig:", nrTC);
        console.log("");

        // 8. 检查 BombPool 配置
        console.log("8. BombPool Configuration:");
        IBombPool bp = IBombPool(BOMB_POOL);
        
        address bpBC = bp.bondCore();
        console.log("   bondCore:", bpBC);
        if (bpBC != BOND_CORE) {
            console.log("   [WARNING] bondCore mismatch!");
        }

        address bpTC = bp.timeConfig();
        console.log("   timeConfig:", bpTC);
        console.log("");

        console.log("========== Check Complete ==========");
    }
}
