// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

interface IPancakeV2Router {
    function addLiquidity(
        address tokenA, address tokenB,
        uint amountADesired, uint amountBDesired,
        uint amountAMin, uint amountBMin,
        address to, uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
}

interface IPancakeV2Factory {
    function createPair(address tokenA, address tokenB) external returns (address pair);
    function getPair(address tokenA, address tokenB) external view returns (address pair);
}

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

/**
 * @title AddLiquidityAndFundUSDT（简化版）
 */
contract AddLiquidityAndFundUSDT is Script {
    address constant V2_FACTORY = 0x6725F303b657a9451d8BA641348b6761A6CC7a17;
    address constant V2_ROUTER = 0xD99D1c33F9fC3444f8101754aBC46c52416550D1;
    address constant V3_NPM = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;

    struct Cfg { address lcv; address eph; address usdt; address deployer; uint256 lcvAmt; uint256 ephV2; uint256 ephV3; uint256 usdtAmt; }

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        Cfg memory c = Cfg({
            lcv: vm.envAddress("LCV_TOKEN"),
            eph: vm.envAddress("EPH_TOKEN"),
            usdt: vm.envAddress("USDT_TOKEN"),
            deployer: vm.addr(pk),
            lcvAmt: vm.envOr("LCV_AMOUNT", uint256(10000e18)),
            ephV2: vm.envOr("EPH_AMOUNT_V2", uint256(1000e18)),
            ephV3: vm.envOr("EPH_AMOUNT_V3", uint256(1000e18)),
            usdtAmt: vm.envOr("USDT_AMOUNT", uint256(100e18))
        });

        vm.startBroadcast(pk);
        console.log("=== Add Liquidity ===");
        
        address pair = _addV2(c);
        address pool = _addV3(c);
        
        vm.stopBroadcast();
        console.log("V2 Pair:", pair);
        console.log("V3 Pool:", pool);
    }

    function _addV2(Cfg memory c) internal returns (address pair) {
        console.log("Step 2: V2 Liquidity");
        IPancakeV2Factory f = IPancakeV2Factory(V2_FACTORY);
        pair = f.getPair(c.lcv, c.eph);
        if (pair == address(0)) pair = f.createPair(c.lcv, c.eph);
        
        IERC20(c.lcv).approve(V2_ROUTER, c.lcvAmt);
        IERC20(c.eph).approve(V2_ROUTER, c.ephV2);
        
        IPancakeV2Router(V2_ROUTER).addLiquidity(c.lcv, c.eph, c.lcvAmt, c.ephV2, 0, 0, c.deployer, block.timestamp + 1 hours);
        console.log("  V2 done");
    }

    function _addV3(Cfg memory c) internal returns (address pool) {
        console.log("Step 3: V3 Liquidity");
        address t0 = c.eph < c.usdt ? c.eph : c.usdt;
        address t1 = c.eph < c.usdt ? c.usdt : c.eph;
        
        INonfungiblePositionManager npm = INonfungiblePositionManager(V3_NPM);
        pool = npm.createAndInitializePoolIfNecessary(t0, t1, 2500, 25054144837504793118641380156);
        
        IERC20(c.eph).approve(V3_NPM, c.ephV3);
        IERC20(c.usdt).approve(V3_NPM, c.usdtAmt);
        
        npm.mint(INonfungiblePositionManager.MintParams({
            token0: t0, token1: t1, fee: 2500,
            tickLower: -887250, tickUpper: 887250,
            amount0Desired: t0 == c.eph ? c.ephV3 : c.usdtAmt,
            amount1Desired: t1 == c.usdt ? c.usdtAmt : c.ephV3,
            amount0Min: 0, amount1Min: 0,
            recipient: c.deployer, deadline: block.timestamp + 1 hours
        }));
        console.log("  V3 done");
    }
}
