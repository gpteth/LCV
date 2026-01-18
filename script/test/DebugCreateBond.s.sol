// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function allowance(address owner, address spender) external view returns (uint256);
}

interface IBondCore {
    function createBond(uint8 packageId, uint256 amountU, bool useInternal) external returns (uint256 bondId);
    function maxActiveBonds() external view returns (uint256);
    function minBondAmountU() external view returns (uint256);
    function maxBondAmountU() external view returns (uint256);
    function bondCooldown() external view returns (uint256);
    function lastBondTime(address user) external view returns (uint256);
    function activeBondCount(address user) external view returns (uint256);
    function canCreateBond(address user, uint256 amountU) external view returns (bool ok, string memory reason);
    function interactionContract() external view returns (address);
    function accountManager() external view returns (address);
    function oracle() external view returns (address);
    function EPH() external view returns (address);
}

interface IAccountManager {
    function isRegistered(address user) external view returns (bool);
    function getWallet(address user) external view returns (address);
}

interface IBondPackages {
    function getPackage(uint8 packageId) external view returns (
        uint8 durationDays,
        uint256 minAmountU,
        uint256 dailyRateWad
    );
}

interface IInteractionContract {
    function treasury() external view returns (address);
    function bondPoolBps() external view returns (uint256);
    function bondTreasuryBps() external view returns (uint256);
}

/**
 * @title DebugCreateBond
 * @notice 调试债券创建失败的原因
 */
contract DebugCreateBond is Script {
    // BSC Testnet 部署地址
    address constant BOND_CORE = 0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1;
    address constant ACCOUNT_MANAGER = 0x800872A84d4F71A10b4e31dEb9A3872233C5a065;
    address constant EPH = 0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756;
    
    uint256 constant BOND_AMOUNT = 500e18; // 最小金额
    uint8 constant PACKAGE_ID = 0;
    
    function run() external view {
        uint256 deployerPrivateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(deployerPrivateKey);
        
        console.log("=== Debug Bond Creation ===");
        console.log("User:", deployer);
        console.log("BondCore:", BOND_CORE);
        console.log("");
        
        // 1. 检查 BondCore 配置
        console.log("1. BondCore Configuration:");
        console.log("   Max active bonds:", IBondCore(BOND_CORE).maxActiveBonds());
        console.log("   Min bond amount:", IBondCore(BOND_CORE).minBondAmountU() / 1e18, "U");
        console.log("   Max bond amount:", IBondCore(BOND_CORE).maxBondAmountU() / 1e18, "U");
        console.log("   Bond cooldown:", IBondCore(BOND_CORE).bondCooldown(), "seconds");
        console.log("");
        
        // 2. 检查用户状态
        console.log("2. User Status:");
        console.log("   Last bond time:", IBondCore(BOND_CORE).lastBondTime(deployer));
        console.log("   Active bond count:", IBondCore(BOND_CORE).activeBondCount(deployer));
        console.log("");
        
        // 3. 检查注册状态
        console.log("3. Registration:");
        bool isRegistered = IAccountManager(ACCOUNT_MANAGER).isRegistered(deployer);
        console.log("   Is registered:", isRegistered);
        if (isRegistered) {
            address wallet = IAccountManager(ACCOUNT_MANAGER).getWallet(deployer);
            console.log("   Wallet:", wallet);
        }
        console.log("");
        
        // 4. 检查 EPH 余额和授权
        console.log("4. EPH Token:");
        uint256 balance = IERC20(EPH).balanceOf(deployer);
        console.log("   Balance:", balance / 1e18, "EPH");
        uint256 allowance = IERC20(EPH).allowance(deployer, BOND_CORE);
        console.log("   Allowance:", allowance / 1e18, "EPH");
        console.log("   Required:", BOND_AMOUNT / 1e18, "EPH");
        console.log("");
        
        // 5. 检查依赖合约
        console.log("5. Dependencies:");
        address ic = IBondCore(BOND_CORE).interactionContract();
        console.log("   InteractionContract:", ic);
        if (ic != address(0)) {
            address treasury = IInteractionContract(ic).treasury();
            console.log("   Treasury:", treasury);
            console.log("   Bond pool BPS:", IInteractionContract(ic).bondPoolBps());
            console.log("   Bond treasury BPS:", IInteractionContract(ic).bondTreasuryBps());
        }
        
        address am = IBondCore(BOND_CORE).accountManager();
        console.log("   AccountManager:", am);
        
        address oracle = IBondCore(BOND_CORE).oracle();
        console.log("   Oracle:", oracle);
        
        address eph = IBondCore(BOND_CORE).EPH();
        console.log("   EPH:", eph);
        console.log("");
        
        // 6. 检查 canCreateBond
        console.log("6. Can Create Bond Check:");
        (bool ok, string memory reason) = IBondCore(BOND_CORE).canCreateBond(deployer, BOND_AMOUNT);
        console.log("   Can create:", ok);
        if (!ok) {
            console.log("   Reason:", reason);
        }
        console.log("");
        
        // 7. 总结
        console.log("=== Summary ===");
        if (!isRegistered) {
            console.log("ERROR: User not registered");
        } else if (balance < BOND_AMOUNT) {
            console.log("ERROR: Insufficient EPH balance");
        } else if (allowance < BOND_AMOUNT) {
            console.log("ERROR: Insufficient EPH allowance");
        } else if (!ok) {
            console.log("ERROR:", reason);
        } else {
            console.log("All checks passed - bond creation should work");
        }
    }
}
