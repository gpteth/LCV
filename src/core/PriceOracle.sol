// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/// ===========================================
/// 接口定义
/// ===========================================

/// @notice Pancake v2 Pair 接口
interface IPancakeV2Pair {
        function getReserves() external view returns (
            uint112 reserve0,
            uint112 reserve1,
            uint32 blockTimestampLast
        );
        function token0() external view returns (address);
        function token1() external view returns (address);
}

/// @notice Pancake v3 Pool 接口（简化版，只需要 sqrtPriceX96）
interface IPancakeV3Pool {
    /// @dev Pancake v3 的 slot0 返回格式可能与标准 Uniswap v3 不同
    /// 我们只需要第一个返回值 sqrtPriceX96
    function slot0() external view returns (
        uint160 sqrtPriceX96,
        int24 tick,
        uint16 observationIndex,
        uint16 observationCardinality,
        uint16 observationCardinalityNext,
        uint32 feeProtocol,  // Pancake v3 使用 uint32 而非 uint8
        bool unlocked
    );
    function fee() external view returns (uint24);
    function token0() external view returns (address);
    function token1() external view returns (address);
}


/**
 * @title PriceOracle
 * @notice 价格预言机 - 从 Pancake v2/v3 读取价格
 * @dev 读取 EPH/USDT（v3）和 LCV/EPH（v2）的价格
 * 
 * 功能：
 * 1. 从 Pancake v3 读取 EPH/USDT 价格
 * 2. 从 Pancake v2 读取 LCV/EPH 价格
 * 3. 计算 LCV/USDT 价格（LCV/EPH * EPH/USDT）
 * 
 * 注意：
 * - MVP 使用现货价格（spot price）
 * - 后续可升级到 TWAP（更安全）
 */
contract PriceOracle {
    /// ===========================================
    /// 状态变量
    /// ===========================================
    
    /// @notice EPH 代币地址
    address public immutable EPH;
    
    /// @notice USDT 代币地址
    address public immutable USDT;
    
    /// @notice LCV 代币地址
    address public immutable LCV;
    
    /// @notice EPH-USDT v3 池地址
    address public immutable ephUsdtPool;
    
    /// @notice LCV-EPH v2 交易对地址
    address public immutable lcvEphPair;
    
    /// @notice EPH 是否是 EPH-USDT 池的 token0
    bool public immutable ephIsToken0InV3;
    
    /// @notice LCV 是否是 LCV-EPH 对的 token0
    bool public immutable lcvIsToken0InV2;

    /// @notice Pancake v3 手续费档位
    /// 500 = 0.05%, 2500 = 0.25%, 10000 = 1%
    uint24 public immutable v3Fee;
    
    /// ===========================================
    /// 构造函数
    /// ===========================================
    
    /**
     * @notice 部署价格预言机
     * @param _EPH EPH 代币地址
     * @param _USDT USDT 代币地址
     * @param _LCV LCV 代币地址
     * @param _ephUsdtPool EPH-USDT v3 池地址
     * @param _lcvEphPair LCV-EPH v2 交易对地址
     */
    constructor(
        address _EPH,
        address _USDT,
        address _LCV,
        address _ephUsdtPool,
        address _lcvEphPair
    ) {
        require(_EPH != address(0), "Oracle: zero EPH");
        require(_USDT != address(0), "Oracle: zero USDT");
        require(_LCV != address(0), "Oracle: zero LCV");
        require(_ephUsdtPool != address(0), "Oracle: zero pool");
        require(_lcvEphPair != address(0), "Oracle: zero pair");
        
        EPH = _EPH;
        USDT = _USDT;
        LCV = _LCV;
        ephUsdtPool = _ephUsdtPool;
        lcvEphPair = _lcvEphPair;
        
        // 确定 token 顺序
        address v3Token0 = IPancakeV3Pool(_ephUsdtPool).token0();
        address v3Token1 = IPancakeV3Pool(_ephUsdtPool).token1();

        // 强约束：这个池子必须就是 EPH/USDT（任意顺序）
        require(
            (v3Token0 == _EPH && v3Token1 == _USDT) || (v3Token0 == _USDT && v3Token1 == _EPH),
            "Oracle: v3 pool not EPH/USDT"
        );

        // 记录池子的 fee tier
        v3Fee = IPancakeV3Pool(_ephUsdtPool).fee();

        ephIsToken0InV3 = v3Token0 == _EPH;
        lcvIsToken0InV2 = IPancakeV2Pair(_lcvEphPair).token0() == _LCV;
    }
    
    /// ===========================================
    /// 价格查询（v3）
    /// ===========================================
    
    /**
     * @notice 从 Pancake v3 获取 EPH 价格（USDT/EPH）
     * @dev 使用 sqrtPriceX96 计算现货价格
     * @return price USDT per 1 EPH（18位小数）
     * 
     * 注意：这是现货价格（Spot Price），实际交易时会有滑点。
     * 测试网流动性低，滑点可能较大。主网流动性充足后，现货价与成交价会非常接近。
     */
    function getEPHPriceUSDT() public view returns (uint256 price) {
        (uint160 sqrtPriceX96, , , , , , ) = IPancakeV3Pool(ephUsdtPool).slot0();
        
        // sqrtPriceX96 = sqrt(price) * 2^96
        // token1PerToken0 = (sqrtPriceX96 / 2^96)^2
        
        // ratioX192 = sqrtPriceX96^2 (Q192 定点数)
        uint256 ratioX192 = uint256(sqrtPriceX96) * uint256(sqrtPriceX96);

        // token1PerToken0（18位小数）= ratioX192 / 2^192 * 1e18
        uint256 token1PerToken0 = (ratioX192 * 1e18) >> 192;
        require(token1PerToken0 > 0, "Oracle: zero price");

        if (ephIsToken0InV3) {
            // token0=EPH, token1=USDT => token1/token0 = USDT/EPH（我们需要的就是这个）
            price = token1PerToken0;
        } else {
            // token0=USDT, token1=EPH => token1/token0 = EPH/USDT，需要取倒数得到 USDT/EPH
            price = (1e36) / token1PerToken0;
        }
    }
    
    /// ===========================================
    /// 价格查询（v2）
    /// ===========================================
    
    /**
     * @notice 从 Pancake v2 获取 LCV 价格（EPH/LCV）
     * @dev 使用储备量计算现货价格
     * @return price EPH per 1 LCV（18位小数）
     */
    function getLCVPriceEPH() public view returns (uint256 price) {
        (uint112 reserve0, uint112 reserve1, ) = IPancakeV2Pair(lcvEphPair).getReserves();
        
        require(reserve0 > 0 && reserve1 > 0, "Oracle: no liquidity");
        
        if (lcvIsToken0InV2) {
            // token0=LCV, token1=EPH => EPH/LCV = reserve1/reserve0
            price = (uint256(reserve1) * 1e18) / uint256(reserve0);
        } else {
            // token0=EPH, token1=LCV => EPH/LCV = reserve0/reserve1
            price = (uint256(reserve0) * 1e18) / uint256(reserve1);
        }
    }
    
    /**
     * @notice 获取 LCV/USDT 价格
     * @dev 计算：LCV/EPH * EPH/USDT
     * @return price LCV 价格（USDT 计价，18位小数）
     */
    function getLCVPriceUSDT() external view returns (uint256 price) {
        uint256 lcvPriceEPH = getLCVPriceEPH();
        uint256 ephPriceUSDT = getEPHPriceUSDT();
        
        // LCV/USDT = (LCV/EPH) * (EPH/USDT)
        price = (lcvPriceEPH * ephPriceUSDT) / 1e18;
    }
    
    /// ===========================================
    /// 辅助函数
    /// ===========================================
    
    /**
     * @notice 计算需要多少 EPH 才能买到指定数量的 U
     * @param amountU U 的数量（18位小数）
     * @return amountEPH 需要的 EPH 数量（18位小数）
     */
    function getEPHAmountForU(uint256 amountU) external view returns (uint256 amountEPH) {
        uint256 ephPrice = getEPHPriceUSDT();  // EPH 价格（USDT 计价）
        require(ephPrice > 0, "Oracle: zero price");
        
        // amountEPH = amountU / ephPrice
        amountEPH = (amountU * 1e18) / ephPrice;
    }
    
    /**
     * @notice 计算指定数量的 EPH 值多少 U
     * @param amountEPH EPH 的数量（18位小数）
     * @return amountU U 的数量（18位小数）
     */
    function getUAmountForEPH(uint256 amountEPH) external view returns (uint256 amountU) {
        uint256 ephPrice = getEPHPriceUSDT();
        
        // amountU = amountEPH * ephPrice
        amountU = (amountEPH * ephPrice) / 1e18;
    }
    
    /**
     * @notice 计算需要多少 EPH 才能买到指定数量的 LCV
     * @param amountLCV LCV 的数量（18位小数）
     * @return amountEPH 需要的 EPH 数量（18位小数）
     */
    function getEPHAmountForLCV(uint256 amountLCV) external view returns (uint256 amountEPH) {
        uint256 lcvPrice = getLCVPriceEPH();  // LCV 价格（EPH 计价）
        require(lcvPrice > 0, "Oracle: zero price");
        
        // amountEPH = amountLCV * lcvPrice
        amountEPH = (amountLCV * lcvPrice) / 1e18;
    }
}

