// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

import "forge-std/Script.sol";
import "@openzeppelin/contracts/token/ERC20/IERC20.sol";

/**
 * @title AddV3Liquidity
 * @notice 向新的 V3 池添加流动性
 */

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

contract AddV3Liquidity is Script {
    address constant V3_POSITION_MANAGER = 0x427bF5b37357632377eCbEC9de3626C71A5396c1;
    
    // 新池子地址 (0.05% fee, 正确价格)
    address constant NEW_POOL = 0x73bCd455EDDbC80161A5Dba1713da44FB421ba01;
    
    // 代币地址
    address constant EPH = 0xe473EEb9aB48644581D6Ef03Fb4a5954900369FB;
    address constant USDT = 0x68eE48DC603c67a9f10598f513fF3A5696Eb51A1;
    
    uint24 constant FEE = 500; // 0.05%
    
    function run() external {
        uint256 privateKey = vm.envUint("PRIVATE_KEY");
        address deployer = vm.addr(privateKey);
        
        console.log("=== Add Liquidity to New V3 Pool ===");
        console.log("Deployer:", deployer);
        console.log("Pool:", NEW_POOL);
        console.log("");
        
        // 获取池子信息
        IPancakeV3Pool pool = IPancakeV3Pool(NEW_POOL);
        address token0 = pool.token0();
        address token1 = pool.token1();
        (, int24 currentTick, , , , , ) = pool.slot0();
        int24 tickSpacing = pool.tickSpacing();
        
        console.log("token0:", token0);
        console.log("token1:", token1);
        console.log("Current tick:", int256(currentTick));
        console.log("Tick spacing:", int256(tickSpacing));
        
        // 检查余额
        uint256 ephBal = IERC20(EPH).balanceOf(deployer);
        uint256 usdtBal = IERC20(USDT).balanceOf(deployer);
        console.log("");
        console.log("EPH balance:", ephBal / 1e18);
        console.log("USDT balance:", usdtBal / 1e18);
        
        // 准备添加流动性
        // 价格是 1 EPH = 10 USDT，所以按 1:10 比例添加
        uint256 ephAmount = 50_000 * 1e18;   // 50,000 EPH
        uint256 usdtAmount = 500_000 * 1e18; // 500,000 USDT
        
        if (ephBal < ephAmount) ephAmount = ephBal / 2;
        if (usdtBal < usdtAmount) usdtAmount = usdtBal / 2;
        
        console.log("");
        console.log("Adding liquidity:");
        console.log("EPH amount:", ephAmount / 1e18);
        console.log("USDT amount:", usdtAmount / 1e18);
        
        vm.startBroadcast(privateKey);
        
        // 授权
        IERC20(EPH).approve(V3_POSITION_MANAGER, ephAmount);
        IERC20(USDT).approve(V3_POSITION_MANAGER, usdtAmount);
        console.log("Approved tokens");
        
        // 计算 tick 范围 (宽范围)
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
        console.log("=== Liquidity Added Successfully ===");
        console.log("NFT Token ID:", tokenId);
        console.log("Liquidity:", uint256(liquidity));
        console.log("Amount0 used:", amount0 / 1e18);
        console.log("Amount1 used:", amount1 / 1e18);
    }
}

