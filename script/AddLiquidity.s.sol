// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title AddLiquidity
 * @notice 为 V2 和 V3 池添加流动性
 */

// Pancake V2 Router 接口
interface IPancakeV2Router {
    function addLiquidity(
        address tokenA,
        address tokenB,
        uint amountADesired,
        uint amountBDesired,
        uint amountAMin,
        uint amountBMin,
        address to,
        uint deadline
    ) external returns (uint amountA, uint amountB, uint liquidity);
}

// Pancake V3 NonfungiblePositionManager 接口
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

contract AddLiquidity is Script {
    // BSC Testnet 地址
    address constant V2_ROUTER = 0xD99D1c33F9fC3444f8101754aBC46c52416550D1;
    address constant V3_POSITION_MANAGER = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;
    
    // 代币地址
    address constant EPH = 0xe473EEb9aB48644581D6Ef03Fb4a5954900369FB;
    address constant USDT = 0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1;
    address constant LCV = 0x36d4bD9b79fA9F4f337EB11a6879c4A8621A377a;
    
    // 池子地址
    address constant EPH_USDT_POOL = 0x4DFE2F42A5571294E21B9d627Bf84018079Cfa0A;
    address constant LCV_EPH_PAIR = 0xa24723B713240e3e79A843A35DbCED7F7Bf8bf8A;
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);
        
        console.log("Deployer:", deployer);
        console.log("");
        
        vm.startBroadcast(privateKey);
        
        // 1. 为 V3 池添加流动性 (EPH-USDT)
        _addV3Liquidity(deployer);
        
        // 2. 为 V2 池添加流动性 (LCV-EPH)
        _addV2Liquidity(deployer);
        
        vm.stopBroadcast();
        
        console.log("");
        console.log("=== Liquidity Added Successfully ===");
    }
    
    function _addV3Liquidity(address deployer) internal {
        console.log("=== Adding V3 Liquidity (EPH-USDT) ===");
        
        // 添加 100,000 EPH 和对应的 USDT
        uint256 ephAmount = 100_000 * 1e18;  // 100,000 EPH
        uint256 usdtAmount = 1_000_000 * 1e18; // 1,000,000 USDT (假设 1 EPH = 10 USDT)
        
        // 检查余额
        uint256 ephBal = IERC20(EPH).balanceOf(deployer);
        uint256 usdtBal = IERC20(USDT).balanceOf(deployer);
        
        console.log("EPH balance:", ephBal / 1e18);
        console.log("USDT balance:", usdtBal / 1e18);
        
        require(ephBal >= ephAmount, "Insufficient EPH");
        require(usdtBal >= usdtAmount, "Insufficient USDT");
        
        // 授权
        IERC20(EPH).approve(V3_POSITION_MANAGER, ephAmount);
        IERC20(USDT).approve(V3_POSITION_MANAGER, usdtAmount);
        console.log("Approved tokens to V3 Position Manager");
        
        // 获取池子信息
        IPancakeV3Pool pool = IPancakeV3Pool(EPH_USDT_POOL);
        (, int24 currentTick, , , , , ) = pool.slot0();
        int24 tickSpacing = pool.tickSpacing();
        address token0 = pool.token0();
        address token1 = pool.token1();
        
        console.log("Current tick:", int256(currentTick));
        console.log("Tick spacing:", int256(tickSpacing));
        
        // 计算 tick 范围（全范围流动性）
        // 对于 0.25% fee，tickSpacing = 50
        int24 tickLower = ((currentTick - 6000) / tickSpacing) * tickSpacing;
        int24 tickUpper = ((currentTick + 6000) / tickSpacing) * tickSpacing;
        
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
            fee: 2500,  // 0.25%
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
        
        console.log("V3 Position minted!");
        console.log("Token ID:", tokenId);
        console.log("Liquidity:", uint256(liquidity));
        console.log("Amount0 used:", amount0 / 1e18);
        console.log("Amount1 used:", amount1 / 1e18);
    }
    
    function _addV2Liquidity(address deployer) internal {
        console.log("");
        console.log("=== Adding V2 Liquidity (LCV-EPH) ===");
        
        // 检查 LCV 余额
        uint256 lcvBal = IERC20(LCV).balanceOf(deployer);
        console.log("LCV balance:", lcvBal / 1e18);
        
        if (lcvBal < 10 * 1e18) {
            console.log("Insufficient LCV, skipping V2 liquidity");
            return;
        }
        
        // 使用所有可用的 LCV
        uint256 lcvAmount = lcvBal;
        uint256 ephAmount = lcvBal / 10;  // 假设 1 LCV = 0.1 EPH
        
        // 授权
        IERC20(LCV).approve(V2_ROUTER, lcvAmount);
        IERC20(EPH).approve(V2_ROUTER, ephAmount);
        console.log("Approved tokens to V2 Router");
        
        // 添加流动性
        (uint amountA, uint amountB, uint liquidity) = IPancakeV2Router(V2_ROUTER).addLiquidity(
            LCV,
            EPH,
            lcvAmount,
            ephAmount,
            0,
            0,
            deployer,
            block.timestamp + 3600
        );
        
        console.log("V2 Liquidity added!");
        console.log("LCV used:", amountA / 1e18);
        console.log("EPH used:", amountB / 1e18);
        console.log("LP tokens:", liquidity / 1e18);
    }
}

