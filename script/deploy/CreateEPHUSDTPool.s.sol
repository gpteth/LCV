// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface INonfungiblePositionManager {
    struct MintParams {
        address token0; address token1; uint24 fee;
        int24 tickLower; int24 tickUpper;
        uint256 amount0Desired; uint256 amount1Desired;
        uint256 amount0Min; uint256 amount1Min;
        address recipient; uint256 deadline;
    }
    function createAndInitializePoolIfNecessary(address token0, address token1, uint24 fee, uint160 sqrtPriceX96) external returns (address);
    function mint(MintParams calldata params) external payable returns (uint256 tokenId, uint128 liquidity, uint256 amount0, uint256 amount1);
}

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/**
 * @title CreateEPHUSDTPool
 * @notice 创建 EPH-USDT V3 Pool（可选添加流动性）
 * 
 * 环境变量:
 *   DO_MINT=true  添加流动性
 *   DO_MINT=false 只创建池子
 */
contract CreateEPHUSDTPool is Script {
    address constant V3_NPM = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;

    struct Cfg { address eph; address usdt; address deployer; uint256 ephAmt; uint256 usdtAmt; bool doMint; }

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        Cfg memory c = Cfg({
            eph: vm.envAddress("EPH_TOKEN"),
            usdt: vm.envAddress("USDT_TOKEN"),
            deployer: vm.addr(pk),
            ephAmt: vm.envOr("EPH_AMOUNT", uint256(1000e18)),
            usdtAmt: vm.envOr("USDT_AMOUNT", uint256(100e18)),
            doMint: vm.envOr("DO_MINT", true)
        });

        vm.startBroadcast(pk);
        console.log("=== Create EPH-USDT V3 Pool ===");
        
        address t0 = c.eph < c.usdt ? c.eph : c.usdt;
        address t1 = c.eph < c.usdt ? c.usdt : c.eph;
        
        INonfungiblePositionManager npm = INonfungiblePositionManager(V3_NPM);
        
        // Create pool: 1 EPH = 0.1 USDT
        address pool = npm.createAndInitializePoolIfNecessary(t0, t1, 2500, 25054144837504793118641380156);
        console.log("Pool:", pool);
        
        if (c.doMint) {
            IERC20(c.eph).approve(V3_NPM, c.ephAmt);
            IERC20(c.usdt).approve(V3_NPM, c.usdtAmt);
            
            (uint256 tokenId, uint128 liq,,) = npm.mint(INonfungiblePositionManager.MintParams({
                token0: t0, token1: t1, fee: 2500,
                tickLower: -887250, tickUpper: 887250,
                amount0Desired: t0 == c.eph ? c.ephAmt : c.usdtAmt,
                amount1Desired: t1 == c.usdt ? c.usdtAmt : c.ephAmt,
                amount0Min: 0, amount1Min: 0,
                recipient: c.deployer, deadline: block.timestamp + 1 hours
            }));
            console.log("NFT ID:", tokenId);
            console.log("Liquidity:", uint256(liq));
        }
        
        vm.stopBroadcast();
    }
}
