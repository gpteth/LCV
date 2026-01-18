# 修复：下单显示 "IC: no reinvest U" 错误

## 问题描述

用户在下单（createBond）时遇到错误：`IC: no reinvest U`

## 根本原因

在 `BondCore.sol` 的 `createBond` 函数中，错误地调用了 `_recordDailyReinvestU(amountU)`，导致：

1. **下单（createBond）** 被错误地记录为复投
2. 但实际上下单不应该记录为复投，只有**复投（reinvest）**才应该记录

这导致了业务逻辑混乱：
- 下单时记录了复投金额
- 但这不符合产品需求（只有复投才应该触发动态奖励池）

## 修复方案

从 `createBond` 函数中移除 `_recordDailyReinvestU(amountU)` 调用。

### 修改前（第 539 行）：
```solidity
activeTotalU[msg.sender] += amountU;

_recordBombOrder(msg.sender, amountU);

_recordDailyReinvestU(amountU);  // ❌ 错误：下单不应该记录为复投

accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);
```

### 修改后：
```solidity
activeTotalU[msg.sender] += amountU;

_recordBombOrder(msg.sender, amountU);

accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);
```

## 验证

确认以下函数仍然正确调用 `_recordDailyReinvestU`：

1. ✅ `reinvest(uint256 bondId, bool useInternal)` - 第 1630 行
2. ✅ `batchReinvestByPackage(...)` - 第 1687 行

## 影响范围

- **修复文件**：`src/bond/BondCore.sol`
- **影响功能**：下单（createBond）
- **不影响**：复投（reinvest、batchReinvest）功能

## 业务逻辑说明

### 正确的业务逻辑：

1. **下单（createBond）**：
   - 用户首次购买债券
   - 不应该记录为复投
   - 不触发动态奖励池

2. **复投（reinvest）**：
   - 用户用已有的利息/本金再次购买债券
   - 应该记录为复投
   - 触发动态奖励池（T+1 兑付发奖）

### 为什么会出现 "IC: no reinvest U" 错误？

在 `InteractionContract.triggerDailyRedemption` 函数中：

```solidity
function triggerDailyRedemption(uint256 day) external {
    require(!redeemed[day], "IC: already redeemed");
    require(dailyReinvestU[day] > 0, "IC: no reinvest U");  // ⚠️ 这里检查
    require(block.timestamp >= (day + 1) * _daySeconds(), "IC: too early");
    // ...
}
```

如果当天没有复投记录（`dailyReinvestU[day] == 0`），就会抛出 "IC: no reinvest U" 错误。

修复后，只有真正的复投操作才会记录到 `dailyReinvestU`，符合业务逻辑。
