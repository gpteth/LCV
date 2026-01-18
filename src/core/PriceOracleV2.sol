// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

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

/**
 * @title PriceOracleV2
 * @notice 价格预言机 - 从 Pancake V2 池子读取真实价格
 * @dev 读取 EPH/USDT（v2）和 LCV/EPH（v2）的价格
 * 
 * 功能：
 * 1. 从 Pancake v2 读取 EPH/USDT 价格
 * 2. 从 Pancake v2 读取 LCV/EPH 价格
 * 3. 计算 LCV/USDT 价格（LCV/EPH * EPH/USDT）
 */
contract PriceOracleV2 {
    /// ===========================================
    /// 状态变量
    /// ===========================================
    
    /// @notice EPH 代币地址
    address public immutable EPH;
    
    /// @notice USDT 代币地址
    address public immutable USDT;
    
    /// @notice LCV 代币地址
    address public immutable LCV;
    
    /// @notice EPH-USDT v2 交易对地址
    address public immutable ephUsdtPair;
    
    /// @notice LCV-EPH v2 交易对地址
    address public immutable lcvEphPair;
    
    /// @notice EPH 是否是 EPH-USDT 对的 token0
    bool public immutable ephIsToken0InEphUsdt;
    
    /// @notice LCV 是否是 LCV-EPH 对的 token0
    bool public immutable lcvIsToken0InLcvEph;
    
    /// ===========================================
    /// 构造函数
    /// ===========================================
    
    /**
     * @notice 部署价格预言机
     * @param _EPH EPH 代币地址
     * @param _USDT USDT 代币地址
     * @param _LCV LCV 代币地址
     * @param _ephUsdtPair EPH-USDT v2 交易对地址
     * @param _lcvEphPair LCV-EPH v2 交易对地址
     */
    constructor(
        address _EPH,
        address _USDT,
        address _LCV,
        address _ephUsdtPair,
        address _lcvEphPair
    ) {
        require(_EPH != address(0), "Oracle: zero EPH");
        require(_USDT != address(0), "Oracle: zero USDT");
        require(_LCV != address(0), "Oracle: zero LCV");
        require(_ephUsdtPair != address(0), "Oracle: zero ephUsdtPair");
        require(_lcvEphPair != address(0), "Oracle: zero lcvEphPair");
        
        EPH = _EPH;
        USDT = _USDT;
        LCV = _LCV;
        ephUsdtPair = _ephUsdtPair;
        lcvEphPair = _lcvEphPair;
        
        // 确定 EPH-USDT 对中的 token 顺序
        address ephUsdtToken0 = IPancakeV2Pair(_ephUsdtPair).token0();
        address ephUsdtToken1 = IPancakeV2Pair(_ephUsdtPair).token1();
        require(
            (ephUsdtToken0 == _EPH && ephUsdtToken1 == _USDT) || 
            (ephUsdtToken0 == _USDT && ephUsdtToken1 == _EPH),
            "Oracle: ephUsdtPair not EPH/USDT"
        );
        ephIsToken0InEphUsdt = ephUsdtToken0 == _EPH;
        
        // 确定 LCV-EPH 对中的 token 顺序
        address lcvEphToken0 = IPancakeV2Pair(_lcvEphPair).token0();
        address lcvEphToken1 = IPancakeV2Pair(_lcvEphPair).token1();
        require(
            (lcvEphToken0 == _LCV && lcvEphToken1 == _EPH) || 
            (lcvEphToken0 == _EPH && lcvEphToken1 == _LCV),
            "Oracle: lcvEphPair not LCV/EPH"
        );
        lcvIsToken0InLcvEph = lcvEphToken0 == _LCV;
    }
    
    /// ===========================================
    /// 价格查询
    /// ===========================================
    
    /**
     * @notice 从 Pancake v2 获取 EPH 价格（USDT/EPH）
     * @dev 使用储备量计算现货价格
     * @return price USDT per 1 EPH（18位小数）
     */
    function getEPHPriceUSDT() public view returns (uint256 price) {
        (uint112 reserve0, uint112 reserve1, ) = IPancakeV2Pair(ephUsdtPair).getReserves();
        
        require(reserve0 > 0 && reserve1 > 0, "Oracle: no liquidity in EPH-USDT");
        
        if (ephIsToken0InEphUsdt) {
            // token0=EPH, token1=USDT => USDT/EPH = reserve1/reserve0
            price = (uint256(reserve1) * 1e18) / uint256(reserve0);
        } else {
            // token0=USDT, token1=EPH => USDT/EPH = reserve0/reserve1
            price = (uint256(reserve0) * 1e18) / uint256(reserve1);
        }
    }
    
    /**
     * @notice 从 Pancake v2 获取 LCV 价格（EPH/LCV）
     * @dev 使用储备量计算现货价格
     * @return price EPH per 1 LCV（18位小数）
     */
    function getLCVPriceEPH() public view returns (uint256 price) {
        (uint112 reserve0, uint112 reserve1, ) = IPancakeV2Pair(lcvEphPair).getReserves();
        
        require(reserve0 > 0 && reserve1 > 0, "Oracle: no liquidity in LCV-EPH");
        
        if (lcvIsToken0InLcvEph) {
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

