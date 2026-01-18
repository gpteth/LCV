# EPH-USDT V3 流动性添加问题

## 当前状态

- ✅ USDT 代币已部署
- ✅ LCV-EPH V2 流动性已添加
- ✅ EPH-USDT V3 Pool 已创建并初始化
- ❌ 流动性添加失败（脚本方式）

## 问题描述

使用 Foundry 脚本调用 `NonfungiblePositionManager.mint()` 一直失败，返回空的 revert。

## 已尝试的方法

1. 全范围流动性 (-887220 到 887220)
2. 有限价格范围（围绕当前 tick）
3. 不同的代币数量组合
4. 不同的 tick 范围

## 可能的原因

1. PancakeSwap V3 测试网实现可能有 bug
2. 空池添加流动性需要特殊处理
3. 需要使用 PancakeSwap SDK 精确计算 tick 和数量
4. （已定位）使用了错误的“V3 NPM”地址：`0x46A15...` 在 BSC Testnet 上不是 `NonfungiblePositionManager`，导致 `mint()` 直接空 revert

## 解决方案

### 方案 1: 使用 PancakeSwap SDK (推荐)

已创建 Node.js 脚本: `script/deploy/add_v3_liquidity.js`

```bash
# 安装依赖
npm install @pancakeswap/v3-sdk @pancakeswap/sdk ethers

# 运行脚本
export PRIVATE_KEY_HEX=0x...
node script/deploy/add_v3_liquidity.js
```

### 方案 2: 等待测试网更新

如果测试网有问题，可能需要等待 PancakeSwap 团队修复。

### 方案 3: 使用主网

如果测试网确实有问题，可以考虑使用 BSC 主网进行测试。

## 池子信息

- Pool 地址: `0xAe39A85DC1E0E1216069121ac7570205e7D58d65`
- EPH Token: `0x19998e603d24C1597C6c6178a380e36Da2302c00`
- USDT Token: `0x386D92d94C3a2Ae4BFe04eD06cC51C08a2e7Bc62`
- Fee: 2500 (0.25%)
- 正确的 NonfungiblePositionManager (BSC Testnet): `0x427bF5b37357632377eCbEC9de3626C71A5396c1`
- `0x46A15B0b27311cedF172AB29E4f4766fbE7F4364` 在测试网是 Router/Wrapper（有 `nonfungiblePositionManager()`），不是 NPM
- 状态: 已创建并初始化，但无流动性

