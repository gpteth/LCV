// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IPancakeV2Factory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}

interface IPancakeV2Router {
    function addLiquidity(
        address tokenA, address tokenB,
        uint amountADesired, uint amountBDesired,
        uint amountAMin, uint amountBMin,
        address to, uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
}

/**
 * @title CreateLCVEPHPair
 * @notice 创建 LCV-EPH V2 Pair 并添加流动性
 */
contract CreateLCVEPHPair is Script {
    address constant V2_FACTORY = 0x6725F303b657a9451d8BA641348b6761A6CC7a17;
    address constant V2_ROUTER = 0xD99D1c33F9fC3444f8101754aBC46c52416550D1;

    struct Cfg { address lcv; address eph; address deployer; uint256 lcvAmt; uint256 ephAmt; }

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        Cfg memory c = Cfg({
            lcv: vm.envAddress("LCV_TOKEN"),
            eph: vm.envAddress("EPH_TOKEN"),
            deployer: vm.addr(pk),
            lcvAmt: vm.envOr("LCV_AMOUNT", uint256(10000e18)),
            ephAmt: vm.envOr("EPH_AMOUNT", uint256(3000e18))
        });

        vm.startBroadcast(pk);
        console.log("=== Create LCV-EPH V2 Pair ===");
        
        // Create or get pair
        IPancakeV2Factory f = IPancakeV2Factory(V2_FACTORY);
        address pair = f.getPair(c.lcv, c.eph);
        if (pair == address(0)) {
            pair = f.createPair(c.lcv, c.eph);
            console.log("Pair created:", pair);
        } else {
            console.log("Pair exists:", pair);
        }
        
        // Check balances
        uint256 lcvBal = IERC20(c.lcv).balanceOf(c.deployer);
        uint256 ephBal = IERC20(c.eph).balanceOf(c.deployer);
        console.log("LCV bal:", lcvBal / 1e18);
        console.log("EPH bal:", ephBal / 1e18);
        
        require(lcvBal >= c.lcvAmt, "Insufficient LCV");
        require(ephBal >= c.ephAmt, "Insufficient EPH");
        
        // Add liquidity
        IERC20(c.lcv).approve(V2_ROUTER, c.lcvAmt);
        IERC20(c.eph).approve(V2_ROUTER, c.ephAmt);
        
        (uint256 amtA, uint256 amtB, uint256 liq) = IPancakeV2Router(V2_ROUTER).addLiquidity(
            c.lcv, c.eph, c.lcvAmt, c.ephAmt, 0, 0, c.deployer, block.timestamp + 1 hours
        );
        
        vm.stopBroadcast();
        console.log("Liquidity added:", liq / 1e18);
        console.log("LCV used:", amtA / 1e18);
        console.log("EPH used:", amtB / 1e18);
    }
}
