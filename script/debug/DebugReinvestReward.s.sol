// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import {Script, console} from "forge-std/Script.sol";

interface IBondCore {
    function bonds(uint256 bondId) external view returns (
        address owner, uint8 packageId, uint256 principalU, uint256 startTime,
        uint256 claimedPrincipalU, uint256 claimedInterestU
    );
    function canReinvest(uint256 bondId) external view returns (bool ok, uint256 reinvestU, uint256 stage);
    function reinvest(uint256 bondId, bool useInternal) external;
    function getActiveBondCount(address user) external view returns (uint256);
    function getUserBondIds(address user) external view returns (uint256[] memory);
}

interface IOnchainRewardsController {
    function dayActivityU(uint256 day, address user) external view returns (uint256);
    function dayTotalActivityU(uint256 day) external view returns (uint256);
    function dayUserCount(uint256 day) external view returns (uint256);
}

interface IInteractionContract {
    function dailyReinvestU(uint256 day) external view returns (uint256);
    function currentDay() external view returns (uint256);
    function triggerDailyRedemption(uint256 day) external;
}

interface IRewardDistributor {
    function dayAvailable(uint256 day) external view returns (uint256);
    function finalizeDay(uint256 day) external;
    function dayFinalized(uint256 day) external view returns (bool);
}

interface IReferralReward {
    function kindAvailable(uint256 day, uint8 kind) external view returns (uint256);
    function pending(uint256 day, uint8 kind, address wallet) external view returns (uint256);
    function computeDay(uint256 day, uint256 maxUsers) external;
    function computeCursor(uint256 day) external view returns (uint256);
    function claimableNow(uint256 day, uint8 kind, address wallet) external view returns (uint256);
}

interface IAccountManager {
    function getReferrer(address user) external view returns (address);
    function getWallet(address user) external view returns (address);
}

interface ITimeConfig {
    function daySeconds() external view returns (uint256);
}

interface IInteractionContractDay {
    function currentDay() external view returns (uint256);
}

interface IERC20 {
    function balanceOf(address) external view returns (uint256);
}

contract DebugReinvestReward is Script {
    IBondCore constant BC = IBondCore(0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1);
    IOnchainRewardsController constant ORC = IOnchainRewardsController(0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB);
    IInteractionContract constant IC = IInteractionContract(0x0Bc9765c243b2693DF0FE7b9803660af3E90472a);
    IRewardDistributor constant RD = IRewardDistributor(0x8cffe15d2bdD6a426d978a800d49a8217505C934);
    IReferralReward constant RR = IReferralReward(0x329969e8E22D5D70d0245EcF3547118ec86E4902);
    IAccountManager constant AM = IAccountManager(0x800872A84d4F71A10b4e31dEb9A3872233C5a065);
    ITimeConfig constant TC = ITimeConfig(0x4Fc576B8BEdA5a0AAFE8cE75feF2a952955EF4B4);
    IERC20 constant LCV = IERC20(0xD39c39c79f2237e0CD0079E995460b52cD96E678);

    uint8 constant KIND_DIRECT = 2;
    uint8 constant KIND_INDIRECT = 3;

    function checkStatus(address user) public view {
        console.log("=== User Status ===");
        console.log("User:", user);
        console.log("Current Day:", IC.currentDay());
        console.log("Wallet:", AM.getWallet(user));
        console.log("Referrer:", AM.getReferrer(user));
        console.log("Active Bonds:", BC.getActiveBondCount(user));
        
        uint256[] memory ids = BC.getUserBondIds(user);
        for (uint256 i = 0; i < ids.length; i++) {
            (address o,, uint256 p,,,) = BC.bonds(ids[i]);
            if (o == address(0)) continue;
            (bool ok, uint256 amt, uint256 stg) = BC.canReinvest(ids[i]);
            console.log("Bond", ids[i], "Principal:", p / 1e18);
            if (ok) console.log("  -> Can reinvest stage", stg, "amount:", amt / 1e18);
        }
    }

    function checkDay(uint256 day, address user) public view {
        console.log("=== Day", day, "===");
        console.log("User Activity:", ORC.dayActivityU(day, user) / 1e18);
        console.log("Total Activity:", ORC.dayTotalActivityU(day) / 1e18);
        console.log("Daily Reinvest:", IC.dailyReinvestU(day) / 1e18);
        console.log("RD Available:", RD.dayAvailable(day) / 1e18);
        console.log("RD Finalized:", RD.dayFinalized(day));
        console.log("RR Direct:", RR.kindAvailable(day, KIND_DIRECT) / 1e18);
        console.log("RR Indirect:", RR.kindAvailable(day, KIND_INDIRECT) / 1e18);
        
        address w = AM.getWallet(user);
        if (w != address(0)) {
            console.log("Pending Direct:", RR.pending(day, KIND_DIRECT, w) / 1e18);
            console.log("Claimable Direct:", RR.claimableNow(day, KIND_DIRECT, w) / 1e18);
        }
    }

    function step1_reinvest(uint256 bondId) public {
        console.log("=== Step 1: Reinvest ===");
        (address owner,,,,,) = BC.bonds(bondId);
        uint256 day = IC.currentDay();
        
        console.log("Before - Activity:", ORC.dayActivityU(day, owner) / 1e18);
        console.log("Before - DailyReinvest:", IC.dailyReinvestU(day) / 1e18);
        
        vm.startBroadcast();
        BC.reinvest(bondId, true);
        vm.stopBroadcast();
        
        console.log("After - Activity:", ORC.dayActivityU(day, owner) / 1e18);
        console.log("After - DailyReinvest:", IC.dailyReinvestU(day) / 1e18);
    }

    function step2_trigger(uint256 day) public {
        console.log("=== Step 2: Trigger Redemption ===");
        vm.startBroadcast();
        IC.triggerDailyRedemption(day);
        vm.stopBroadcast();
        console.log("RD Available:", RD.dayAvailable(day) / 1e18);
    }

    function step3_finalize(uint256 day) public {
        console.log("=== Step 3: Finalize ===");
        vm.startBroadcast();
        RD.finalizeDay(day);
        vm.stopBroadcast();
        console.log("RR Direct:", RR.kindAvailable(day, KIND_DIRECT) / 1e18);
        console.log("RR Indirect:", RR.kindAvailable(day, KIND_INDIRECT) / 1e18);
    }

    function step4_compute(uint256 day, uint256 max) public {
        console.log("=== Step 4: Compute ===");
        vm.startBroadcast();
        RR.computeDay(day, max);
        vm.stopBroadcast();
        console.log("Cursor:", RR.computeCursor(day));
    }

    function step5_checkPending(uint256 day, address user) public view {
        console.log("=== Step 5: Check Pending ===");
        address ref = AM.getReferrer(user);
        if (ref == address(0)) { console.log("No referrer"); return; }
        address w = AM.getWallet(ref);
        console.log("Referrer:", ref);
        console.log("Pending:", RR.pending(day, KIND_DIRECT, w) / 1e18);
    }
}
