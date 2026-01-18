// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "forge-std/console.sol";

interface INonfungiblePositionManager {
    struct MintParams {
        address token0;
        address token1;
        uint24 fee;
        int24 tickLower;
        int24 tickUpper;
        uint256 amount0Desired;
        uint256 amount1Desired;
        uint256 amount0Min;
        uint256 amount1Min;
        address recipient;
        uint256 deadline;
    }
    
    function mint(MintParams calldata params)
        external
        payable
        returns (
            uint256 tokenId,
            uint128 liquidity,
            uint256 amount0,
            uint256 amount1
        );
}

interface IERC20 {
    function approve(address spender, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
}

/**
 * @notice 给已存在的 EPH-USDT V3 Pool 添加流动性
 * 
 * 使用方法：
 * forge script script/deploy/AddV3LiquidityOnly.s.sol:AddV3LiquidityOnly \
 *     --rpc-url bsc_testnet \
 *     --broadcast \
 *     --gas-price 2000000000 \
 *     --legacy \
 *     -vv
 * 
 * 环境变量：
 * - PRIVATE_KEY: 部署者私钥（十进制）
 * - EPH_TOKEN: EPH Token 地址
 * - USDT_TOKEN: USDT Token 地址
 * - EPH_AMOUNT: 要添加的 EPH 数量（可选，默认 1000 * 1e18）
 * - USDT_AMOUNT: 要添加的 USDT 数量（可选，默认 100 * 1e18）
 */
contract AddV3LiquidityOnly is Script {
    // BSC Testnet: 真正的 NonfungiblePositionManager（可 mint）
    // 注意：0x46A15... 在 BSC Testnet 上不是 NPM，而是一个包含 nonfungiblePositionManager() 的 Router/Wrapper
    address internal constant PANCAKE_V3_NPM = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;

    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address eph = vm.envAddress("EPH_TOKEN");
        address usdt = vm.envAddress("USDT_TOKEN");
        uint24 fee = 2500; // 0.25%
        
        uint256 ephAmount = vm.envOr("EPH_AMOUNT", uint256(1000 * 1e18));
        uint256 usdtAmount = vm.envOr("USDT_AMOUNT", uint256(100 * 1e18));

        vm.startBroadcast(pk);
        
        address deployer = vm.addr(pk);

        console.log("=== Add Liquidity to EPH-USDT V3 Pool ===");
        console.log("Deployer:", deployer);
        console.log("EPH Token:", eph);
        console.log("USDT Token:", usdt);
        console.log("EPH Amount:", ephAmount / 1e18);
        console.log("USDT Amount:", usdtAmount / 1e18);

        // 确定 token0 和 token1（按地址排序）
        address token0 = eph < usdt ? eph : usdt;
        address token1 = eph < usdt ? usdt : eph;
        
        console.log("token0:", token0);
        console.log("token1:", token1);

        // 检查余额
        uint256 ephBalance = IERC20(eph).balanceOf(deployer);
        uint256 usdtBalance = IERC20(usdt).balanceOf(deployer);
        
        console.log("EPH Balance:", ephBalance / 1e18);
        console.log("USDT Balance:", usdtBalance / 1e18);
        
        require(ephBalance >= ephAmount, "Insufficient EPH balance");
        require(usdtBalance >= usdtAmount, "Insufficient USDT balance");

        INonfungiblePositionManager npm = INonfungiblePositionManager(PANCAKE_V3_NPM);

        // 授权 NPM（使用更大的授权量，避免多次授权）
        console.log("Approving NPM...");
        IERC20(eph).approve(PANCAKE_V3_NPM, type(uint256).max);
        IERC20(usdt).approve(PANCAKE_V3_NPM, type(uint256).max);
        console.log("Approval done");

        // 添加流动性（全范围）
        // fee=2500 的 tickSpacing=50，tick 必须是 50 的倍数
        console.log("Adding liquidity...");
        int24 tickLower = -887250;
        int24 tickUpper = 887250;
        INonfungiblePositionManager.MintParams memory params = INonfungiblePositionManager.MintParams({
            token0: token0,
            token1: token1,
            fee: fee,
            tickLower: tickLower,
            tickUpper: tickUpper,
            amount0Desired: token0 == eph ? ephAmount : usdtAmount,
            amount1Desired: token1 == usdt ? usdtAmount : ephAmount,
            amount0Min: 0,
            amount1Min: 0,
            recipient: deployer,
            deadline: block.timestamp + 1 hours
        });

        console.log("Calling mint...");
        (uint256 tokenId, uint128 liquidity, uint256 amount0, uint256 amount1) = npm.mint(params);

        console.log("Liquidity added successfully!");
        console.log("  NFT Token ID:", tokenId);
        console.log("  Liquidity:", uint256(liquidity));
        console.log("  Amount0:", amount0);
        console.log("  Amount1:", amount1);

        vm.stopBroadcast();
        
        console.log("\n=== Summary ===");
        console.log("EPH-USDT V3 Pool liquidity added");
        console.log("NFT Token ID:", tokenId);
    }
}

