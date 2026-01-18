// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title CreateNewV3Pool
 * @notice 创建新的 EPH-USDT V3 池 (0.05% fee)，设置正确的初始价格 1 EPH = 10 USDT
 */

// NonfungiblePositionManager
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
        
    function createAndInitializePoolIfNecessary(
        address token0,
        address token1,
        uint24 fee,
        uint160 sqrtPriceX96
    ) external payable returns (address pool);
}

interface IPancakeV3Pool {
    function slot0() external view returns (
        uint160 sqrtPriceX96,
        int24 tick,
        uint16 observationIndex,
        uint16 observationCardinality,
        uint16 observationCardinalityNext,
        uint32 feeProtocol,
        bool unlocked
    );
    function tickSpacing() external view returns (int24);
    function token0() external view returns (address);
    function token1() external view returns (address);
}

interface IPancakeV3Factory {
    function getPool(address tokenA, address tokenB, uint24 fee) external view returns (address);
}

contract CreateNewV3Pool is Script {
    // BSC Testnet PancakeSwap V3 地址
    address constant V3_FACTORY = 0x0BFbCF9fa4f9C56B0F40a671Ad40E0805A091865;
    address constant V3_POSITION_MANAGER = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;
    
    // 代币地址
    address constant EPH = 0xe473EEb9aB48644581D6Ef03Fb4a5954900369FB;
    address constant USDT = 0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1;
    
    // 使用 0.05% fee tier (500) - 不同于已存在的 0.25% 池子
    uint24 constant FEE = 500;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);
        
        console.log("=== Create New V3 Pool (0.05% fee) ===");
        console.log("Deployer:", deployer);
        console.log("");
        
        // 确定 token0 和 token1 (按地址排序)
        address token0;
        address token1;
        if (uint160(EPH) < uint160(USDT)) {
            token0 = EPH;
            token1 = USDT;
        } else {
            token0 = USDT;
            token1 = EPH;
        }
        
        console.log("token0:", token0);
        console.log("token1:", token1);
        console.log("Fee tier: 0.05% (500)");
        console.log("");
        
        // 计算 sqrtPriceX96 for 1 EPH = 10 USDT
        // token0 = USDT, token1 = EPH
        // 我们想要 1 EPH = 10 USDT，即 1 USDT = 0.1 EPH
        // price = token1/token0 = EPH/USDT = 0.1
        // sqrtPriceX96 = sqrt(0.1) * 2^96 = 0.316227766... * 2^96
        // = 25054144837504793118641380157
        uint160 sqrtPriceX96 = 25054144837504793118641380157;
        
        console.log("Target price: 1 EPH = 10 USDT");
        console.log("sqrtPriceX96:", sqrtPriceX96);
        console.log("");
        
        // 检查这个 fee tier 的池子是否已存在
        address existingPool = IPancakeV3Factory(V3_FACTORY).getPool(token0, token1, FEE);
        console.log("Existing 0.05% pool:", existingPool);
        
        vm.startBroadcast(privateKey);
        
        address newPool;
        
        if (existingPool == address(0)) {
            // 创建新池子
            console.log("");
            console.log("Creating new pool with 0.05% fee...");
            newPool = INonfungiblePositionManager(V3_POSITION_MANAGER)
                .createAndInitializePoolIfNecessary(token0, token1, FEE, sqrtPriceX96);
            console.log("New pool created:", newPool);
        } else {
            console.log("Pool already exists, using it");
            newPool = existingPool;
        }
        
        // 验证价格
        (uint160 currentSqrtPrice, int24 currentTick, , , , , ) = IPancakeV3Pool(newPool).slot0();
        console.log("");
        console.log("Pool sqrtPriceX96:", currentSqrtPrice);
        console.log("Pool tick:", int256(currentTick));
        
        // 添加流动性
        console.log("");
        console.log("=== Adding Liquidity ===");
        
        // 准备代币数量 - 按 1 EPH = 10 USDT 的比例
        uint256 ephAmount = 50_000 * 1e18;   // 50,000 EPH
        uint256 usdtAmount = 500_000 * 1e18; // 500,000 USDT
        
        // 检查余额
        uint256 ephBal = IERC20(EPH).balanceOf(deployer);
        uint256 usdtBal = IERC20(USDT).balanceOf(deployer);
        console.log("EPH balance:", ephBal / 1e18);
        console.log("USDT balance:", usdtBal / 1e18);
        
        // 调整数量
        if (ephBal < ephAmount) {
            ephAmount = ephBal / 2; // 使用一半
        }
        if (usdtBal < usdtAmount) {
            usdtAmount = usdtBal / 2; // 使用一半
        }
        
        console.log("Using EPH:", ephAmount / 1e18);
        console.log("Using USDT:", usdtAmount / 1e18);
        
        // 授权
        IERC20(EPH).approve(V3_POSITION_MANAGER, ephAmount);
        IERC20(USDT).approve(V3_POSITION_MANAGER, usdtAmount);
        console.log("Approved tokens");
        
        // 获取 tick spacing
        int24 tickSpacing = IPancakeV3Pool(newPool).tickSpacing();
        console.log("Tick spacing:", int256(tickSpacing));
        
        // 计算 tick 范围 (宽范围，覆盖大部分价格波动)
        int24 tickLower = ((currentTick - 50000) / tickSpacing) * tickSpacing;
        int24 tickUpper = ((currentTick + 50000) / tickSpacing) * tickSpacing;
        
        console.log("Tick lower:", int256(tickLower));
        console.log("Tick upper:", int256(tickUpper));
        
        // 确定 amount0 和 amount1
        uint256 amount0Desired;
        uint256 amount1Desired;
        
        if (token0 == USDT) {
            amount0Desired = usdtAmount;
            amount1Desired = ephAmount;
        } else {
            amount0Desired = ephAmount;
            amount1Desired = usdtAmount;
        }
        
        // 添加流动性
        INonfungiblePositionManager.MintParams memory params = INonfungiblePositionManager.MintParams({
            token0: token0,
            token1: token1,
            fee: FEE,
            tickLower: tickLower,
            tickUpper: tickUpper,
            amount0Desired: amount0Desired,
            amount1Desired: amount1Desired,
            amount0Min: 0,
            amount1Min: 0,
            recipient: deployer,
            deadline: block.timestamp + 3600
        });
        
        (uint256 tokenId, uint128 liquidity, uint256 amount0, uint256 amount1) = 
            INonfungiblePositionManager(V3_POSITION_MANAGER).mint(params);
        
        vm.stopBroadcast();
        
        console.log("");
        console.log("=== Liquidity Added ===");
        console.log("NFT Token ID:", tokenId);
        console.log("Liquidity:", uint256(liquidity));
        console.log("Amount0 used:", amount0 / 1e18);
        console.log("Amount1 used:", amount1 / 1e18);
        console.log("");
        console.log("========================================");
        console.log("NEW POOL ADDRESS:", newPool);
        console.log("========================================");
        console.log("");
        console.log("Next steps:");
        console.log("1. Update EPH_USDT_POOL in deployments.bsc_testnet.json to:", newPool);
        console.log("2. Redeploy PriceOracle with new pool address (fee=500)");
        console.log("3. Update BondCore to use new PriceOracle");
    }
}

