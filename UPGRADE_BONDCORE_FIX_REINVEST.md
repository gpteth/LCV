# BondCore 合约升级记录 - 修复复投记录问题

## 升级时间
2026-01-17

## 升级原因
修复 `createBond` 函数错误地记录复投的问题。

### 问题描述
- 用户在下单（createBond）时遇到错误：`IC: no reinvest U`
- 根本原因：`createBond` 函数错误地调用了 `_recordDailyReinvestU(amountU)`
- 业务逻辑错误：下单不应该记录为复投，只有复投操作才应该记录

## 升级内容

### 修改的合约
- **BondCore** (`src/bond/BondCore.sol`)

### 具体修改
从 `createBond` 函数中移除 `_recordDailyReinvestU(amountU)` 调用（第 539 行）

**修改前：**
```solidity
activeTotalU[msg.sender] += amountU;
_recordBombOrder(msg.sender, amountU);
_recordDailyReinvestU(amountU);  // ❌ 错误
accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);
```

**修改后：**
```solidity
activeTotalU[msg.sender] += amountU;
_recordBombOrder(msg.sender, amountU);
accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);
```

### 保持不变的功能
- ✅ `reinvest` 函数仍然正确调用 `_recordDailyReinvestU`
- ✅ `batchReinvestByPackage` 函数仍然正确调用 `_recordDailyReinvestU`

## 部署信息

### BSC 测试网 (Chain ID: 97)

| 项目 | 地址 | 说明 |
|------|------|------|
| BondCore Proxy | `0x1A5Ae8b2BaEA753DDfA397e0DADd710a158D23b1` | 代理合约（地址不变） |
| 新实现合约 | `0x10841EfE64DC296b93F412Aa741a1Cada3e23330` | 新部署的实现合约 |
| 部署者 | `0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28` | 部署账户 |

### 验证状态
✅ 合约已在 BSCScan 上验证
- 验证链接: https://testnet.bscscan.com/address/0x10841efe64dc296b93f412aa741a1cada3e23330

### Gas 消耗
- 预估 Gas: 7,158,059
- 实际消耗: ~0.0007 BNB

## 升级脚本
```bash
forge script script/upgrade/UpgradeBondCoreFixReinvest.s.sol:UpgradeBondCoreFixReinvest \
  --rpc-url bsc_testnet \
  --broadcast \
  --legacy
```

## 影响范围

### 修复的问题
1. ✅ 下单（createBond）不再错误地记录为复投
2. ✅ 只有真正的复投操作才会记录到 `InteractionContract.dailyReinvestU`
3. ✅ 解决了 "IC: no reinvest U" 错误

### 业务逻辑
- **下单（createBond）**：用户首次购买债券，不记录复投，不触发动态奖励池
- **复投（reinvest）**：用户用已有的利息/本金再次购买债券，记录复投，触发动态奖励池（T+1 兑付发奖）

## 测试建议

### 测试场景 1：下单不记录复投
1. 获取当前天数：`day = block.timestamp / daySeconds`
2. 检查初始复投金额：`InteractionContract.dailyReinvestU(day)` 应该为 0
3. 用户下单：`BondCore.createBond(0, 100e18, false)`
4. 再次检查复投金额：`InteractionContract.dailyReinvestU(day)` 应该仍为 0 ✅

### 测试场景 2：复投正确记录
1. 等待债券可以复投（30天后）
2. 获取当前天数：`day = block.timestamp / daySeconds`
3. 检查初始复投金额：`InteractionContract.dailyReinvestU(day)`
4. 用户复投：`BondCore.reinvest(bondId, false)`
5. 检查复投金额增加：`InteractionContract.dailyReinvestU(day)` 应该增加 ✅

### 测试场景 3：T+1 兑付不再报错
1. 用户复投（记录到 day N）
2. 等到 day N+1
3. 调用：`InteractionContract.triggerDailyRedemption(N)`
4. 应该成功执行，不再报 "IC: no reinvest U" 错误 ✅

## 回滚方案
如果需要回滚到旧版本，可以使用以下命令：
```bash
# 获取旧实现合约地址（从之前的部署记录）
# 然后调用 upgradeToAndCall 回滚
```

## 相关文档
- 问题分析：`FIX_CREATE_BOND_NO_REINVEST.md`
- 升级脚本：`script/upgrade/UpgradeBondCoreFixReinvest.s.sol`
- 部署配置：`deployments.bsc_testnet.json`

## 备注
- 升级使用 UUPS 模式，只有 owner 可以升级
- 升级后代理地址不变，用户无需更新前端配置
- 所有状态数据（用户债券、余额等）保持不变
