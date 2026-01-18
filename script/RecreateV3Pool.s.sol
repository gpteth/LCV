// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title RecreateV3Pool
 * @notice 重新创建 EPH-USDT V3 池，设置正确的初始价格 1 EPH = 10 USDT
 */

// PancakeSwap V3 Factory
interface IPancakeV3Factory {
    function createPool(
        address tokenA,
        address tokenB,
        uint24 fee
    ) external returns (address pool);
    
    function getPool(
        address tokenA,
        address tokenB,
        uint24 fee
    ) external view returns (address pool);
}

// PancakeSwap V3 Pool
interface IPancakeV3Pool {
    function initialize(uint160 sqrtPriceX96) external;
    function token0() external view returns (address);
    function token1() external view returns (address);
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
}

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

contract RecreateV3Pool is Script {
    // BSC Testnet PancakeSwap V3 地址
    address constant V3_FACTORY = 0x0BFbCF9fa4f9C56B0F40a671Ad40E0805A091865;
    address constant V3_POSITION_MANAGER = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;
    
    // 代币地址
    address constant EPH = 0xe473EEb9aB48644581D6Ef03Fb4a5954900369FB;
    address constant USDT = 0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1;
    
    // 费率：0.25% = 2500
    uint24 constant FEE = 2500;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);
        
        console.log("=== Recreate V3 Pool ===");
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
        console.log("");
        
        // 计算 sqrtPriceX96
        // 我们想要 1 EPH = 10 USDT
        // 
        // sqrtPriceX96 = sqrt(price) * 2^96
        // 其中 price = token1 / token0
        //
        // 如果 token0 = USDT, token1 = EPH:
        //   price = EPH/USDT，我们想要 1 USDT = 0.1 EPH，所以 price = 0.1
        //   sqrtPriceX96 = sqrt(0.1) * 2^96 ≈ 25054144837504793118641380157
        //
        // 如果 token0 = EPH, token1 = USDT:
        //   price = USDT/EPH，我们想要 1 EPH = 10 USDT，所以 price = 10
        //   sqrtPriceX96 = sqrt(10) * 2^96 ≈ 250541448375047931186413801569
        
        uint160 sqrtPriceX96;
        if (token0 == EPH) {
            // token0=EPH, token1=USDT, price=10
            // sqrt(10) * 2^96
            sqrtPriceX96 = 250541448375047931186413801569;
            console.log("Price setup: token0=EPH, token1=USDT");
            console.log("Target: 1 EPH = 10 USDT");
        } else {
            // token0=USDT, token1=EPH, price=0.1
            // sqrt(0.1) * 2^96
            sqrtPriceX96 = 25054144837504793118641380157;
            console.log("Price setup: token0=USDT, token1=EPH");
            console.log("Target: 1 EPH = 10 USDT (inverted)");
        }
        console.log("sqrtPriceX96:", sqrtPriceX96);
        console.log("");
        
        vm.startBroadcast(privateKey);
        
        // 检查是否已存在池子
        address existingPool = IPancakeV3Factory(V3_FACTORY).getPool(token0, token1, FEE);
        console.log("Existing pool:", existingPool);
        
        address newPool;
        
        if (existingPool == address(0)) {
            // 创建新池子
            console.log("Creating new pool...");
            newPool = INonfungiblePositionManager(V3_POSITION_MANAGER)
                .createAndInitializePoolIfNecessary(token0, token1, FEE, sqrtPriceX96);
            console.log("New pool created:", newPool);
        } else {
            // 池子已存在，需要使用不同的 fee tier 或者手动调整价格
            console.log("Pool already exists at:", existingPool);
            console.log("");
            console.log("Checking current price...");
            
            (uint160 currentSqrtPrice, , , , , , ) = IPancakeV3Pool(existingPool).slot0();
            console.log("Current sqrtPriceX96:", currentSqrtPrice);
            
            // 使用现有池子
            newPool = existingPool;
            
            // 注意：V3 池子一旦创建，初始价格无法直接修改
            // 只能通过交易来调整价格
            console.log("");
            console.log("NOTE: Pool already initialized. Price can only be changed via trading.");
        }
        
        // 添加流动性
        console.log("");
        console.log("=== Adding Liquidity ===");
        
        // 准备代币数量
        uint256 ephAmount = 100_000 * 1e18;   // 100,000 EPH
        uint256 usdtAmount = 1_000_000 * 1e18; // 1,000,000 USDT
        
        // 检查余额
        uint256 ephBal = IERC20(EPH).balanceOf(deployer);
        uint256 usdtBal = IERC20(USDT).balanceOf(deployer);
        console.log("EPH balance:", ephBal / 1e18);
        console.log("USDT balance:", usdtBal / 1e18);
        
        if (ephBal < ephAmount) {
            console.log("Insufficient EPH, using available balance");
            ephAmount = ephBal;
        }
        if (usdtBal < usdtAmount) {
            console.log("Insufficient USDT, using available balance");
            usdtAmount = usdtBal;
        }
        
        // 授权
        IERC20(EPH).approve(V3_POSITION_MANAGER, ephAmount);
        IERC20(USDT).approve(V3_POSITION_MANAGER, usdtAmount);
        console.log("Approved tokens");
        
        // 获取 tick 信息
        (, int24 currentTick, , , , , ) = IPancakeV3Pool(newPool).slot0();
        int24 tickSpacing = IPancakeV3Pool(newPool).tickSpacing();
        
        console.log("Current tick:", int256(currentTick));
        console.log("Tick spacing:", int256(tickSpacing));
        
        // 计算 tick 范围 (宽范围)
        int24 tickLower = ((currentTick - 10000) / tickSpacing) * tickSpacing;
        int24 tickUpper = ((currentTick + 10000) / tickSpacing) * tickSpacing;
        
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
        console.log("=== Summary ===");
        console.log("Pool address:", newPool);
        console.log("");
        console.log("Next steps:");
        console.log("1. Update EPH_USDT_POOL in deployments.bsc_testnet.json");
        console.log("2. Redeploy PriceOracle with new pool address");
        console.log("3. Update BondCore to use new PriceOracle");
    }
}

