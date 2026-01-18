// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";

interface IUUPSUpgradeable {
    function owner() external view returns (address);
}

/**
 * @title CheckContractOwners
 * @notice 检查所有合约的 owner 地址
 */
contract CheckContractOwners is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant INTERACTION_CONTRACT = 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a;
    address constant REWARD_DISTRIBUTOR = 0x8cffe15d2bdD6a426d978a800d49a8217505C934;
    address constant REFERRAL_REWARD = 0x329969e8E22D5D70d0245EcF3547118ec86E4902;
    address constant PERFORMANCE_REWARD = 0x366aD1abA2Da90348cCdC68304C89321A508f600;
    address constant NODE_REWARD = 0x598039eaaa2929938B7bF02B21f0f64A19DC8f5A;
    address constant SMALL_AREA_REWARD = 0x494e0B721711648210b036c63C0D485a66cfE018;
    address constant BOMB_POOL = 0xb8C9C48b1aACc040c5Ee4c99C6B46E074203A4b4;
    address constant LCV_TOKEN = 0xD39c39c79f2237e0CD0079E995460b52cD96E678;

    function run() external view {
        address deployer = 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28;
        
        console.log("========== Contract Ownership Check ==========");
        console.log("Expected Owner (Deployer):", deployer);
        console.log("");

        _checkOwner("BondCore", BOND_CORE, deployer);
        _checkOwner("InteractionContract", INTERACTION_CONTRACT, deployer);
        _checkOwner("RewardDistributor", REWARD_DISTRIBUTOR, deployer);
        _checkOwner("ReferralReward", REFERRAL_REWARD, deployer);
        _checkOwner("PerformanceReward", PERFORMANCE_REWARD, deployer);
        _checkOwner("NodeReward", NODE_REWARD, deployer);
        _checkOwner("SmallAreaReward", SMALL_AREA_REWARD, deployer);
        _checkOwner("BombPool", BOMB_POOL, deployer);
        _checkOwner("LCVToken", LCV_TOKEN, deployer);
        
        console.log("");
        console.log("========== Summary ==========");
        console.log("Check complete. See above for any ownership mismatches.");
    }

    function _checkOwner(string memory name, address contractAddr, address expectedOwner) internal view {
        try IUUPSUpgradeable(contractAddr).owner() returns (address actualOwner) {
            bool isCorrect = actualOwner == expectedOwner;
            console.log(string.concat(name, ":"));
            console.log("  Address:", contractAddr);
            console.log("  Owner:", actualOwner);
            console.log("  Correct:", isCorrect ? "YES" : "NO");
            if (!isCorrect) {
                console.log("  *** OWNERSHIP MISMATCH ***");
            }
            console.log("");
        } catch {
            console.log(string.concat(name, ":"));
            console.log("  Address:", contractAddr);
            console.log("  Owner: FAILED TO READ");
            console.log("  *** ERROR READING OWNER ***");
            console.log("");
        }
    }
}