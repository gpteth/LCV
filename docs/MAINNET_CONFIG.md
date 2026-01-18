# BSC 公网部署配置

> 最后更新：2026-01-10

## 公网代币地址

| 代币 | 地址 | 说明 |
|-----|------|-----|
| **EPH** | `0xB7571B74F5B72AF633C98ccE916727D09115B746` | EPHYRA 代币，总供应量 10亿 |
| **USDT** | `0x55d398326f99059fF775485246999027B3197955` | BSC 公网官方 USDT |
| **LCV** | _(待部署)_ | 需要新部署 |

## 公网流动性池

### EPH-USDT 池（PancakeSwap V3）

| 参数 | 值 |
|-----|-----|
| 池子地址 | `0x1bb54751b09a220211c0b04fd5229c6a88ec2a64` |
| token0 | `0x55d398326f99059fF775485246999027B3197955` (USDT) |
| token1 | `0xB7571B74F5B72AF633C98ccE916727D09115B746` (EPH) |
| fee | 100 (0.01%) |

### LCV-EPH 池（PancakeSwap V2）

| 参数 | 值 |
|-----|-----|
| 池子地址 | _(待创建)_ |
| LCV | _(待部署)_ |
| EPH | `0xB7571B74F5B72AF633C98ccE916727D09115B746` |

---

## PriceOracle 配置

### ⚠️ 关键配置差异

| 参数 | 测试网 | 公网 | 说明 |
|-----|-------|------|-----|
| `EPH` | `0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756` | `0xB7571B74F5B72AF633C98ccE916727D09115B746` | EPH 代币地址 |
| `USDT` | _(测试网地址)_ | `0x55d398326f99059fF775485246999027B3197955` | USDT 代币地址 |
| `ephUsdtPool` | `0xBaDc764a22b9d7007Da6b0D739E7B034518F5B8b` | `0x1bb54751b09a220211c0b04fd5229c6a88ec2a64` | V3 池子地址 |
| `ephIsToken0InV3` | `true` | **`false`** | ⚠️ 公网 EPH 是 token1！|
| `lcvEphPair` | _(测试网地址)_ | _(待创建)_ | V2 池子地址 |
| `lcvIsToken0InV2` | _(取决于部署)_ | _(取决于部署)_ | 需要检查 |

---

## 需要更新的合约

上公网时，以下合约需要用公网地址重新配置：

### 1. PriceOracle
```solidity
// 构造函数参数
EPH = 0xB7571B74F5B72AF633C98ccE916727D09115B746
USDT = 0x55d398326f99059fF775485246999027B3197955
ephUsdtPool = 0x1bb54751b09a220211c0b04fd5229c6a88ec2a64
ephIsToken0InV3 = false  // ⚠️ 重要！
lcvEphPair = (待创建)
lcvIsToken0InV2 = (待确认)
```

### 2. BondCore
```solidity
EPH = 0xB7571B74F5B72AF633C98ccE916727D09115B746
```

### 3. InteractionContract
```solidity
EPH = 0xB7571B74F5B72AF633C98ccE916727D09115B746
LCV = (待部署)
```

### 4. LiquidityManager
```solidity
EPH = 0xB7571B74F5B72AF633C98ccE916727D09115B746
LCV = (待部署)
lcvEphPair = (待创建)
```

### 5. UserWallet / UserWalletFactory
```solidity
EPH = 0xB7571B74F5B72AF633C98ccE916727D09115B746
LCV = (待部署)
```

---

## 部署检查清单

- [ ] 部署 LCV 代币
- [ ] 创建 LCV-EPH V2 池并添加初始流动性
- [ ] 确认 LCV 在 V2 池中是 token0 还是 token1
- [ ] 部署 PriceOracle（使用公网地址）
- [ ] 验证 `getEPHPriceUSDT()` 返回正确价格
- [ ] 验证 `getLCVPriceEPH()` 返回正确价格
- [ ] 部署其他合约（BondCore、InteractionContract 等）
- [ ] 配置所有合约间的引用关系
- [ ] 测试完整流程

---

## 测试网配置（备份）

仅供参考，不要用于公网：

| 合约 | 测试网地址 |
|-----|-----------|
| EPH | `0x404EE9C8fBcC35b91b027E52B12DDb7Aa71a5756` |
| USDT | _(测试网地址)_ |
| LCV | _(测试网地址)_ |
| PriceOracle | `0x9a204C12a823cB290Ea71fF1D24fd1D5B61417e2` |
| BondCore | `0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1` |
| InteractionContract | _(测试网地址)_ |

---

## 注意事项

1. **ephIsToken0InV3 必须设为 false**
   - 公网 EPH-USDT 池中，USDT 是 token0，EPH 是 token1
   - 如果设错，价格计算会颠倒！

2. **确认 LCV 在 V2 池中的位置**
   - 创建 LCV-EPH 池后，需要检查 LCV 是 token0 还是 token1
   - 相应设置 `lcvIsToken0InV2`

3. **PancakeSwap Router 地址**
   - V2 Router: `0x10ED43C718714eb63d5aA57B78B54704E256024E`
   - V3 Router: 需要确认

4. **WBNB 地址（如需要）**
   - `0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c`

