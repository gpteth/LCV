# LCV 动态收益与爆破池测试指南

> ⚠️ **测试环境时间加速**：10 分钟 = 1 天
> 
> 本文档专注于动态收益和爆破池的测试，基础功能（注册、下单、复投）请按前端操作。

---

## 目录

1. [测试环境与时间规则](#1-测试环境与时间规则)
2. [合约地址速查](#2-合约地址速查)
3. [动态收益概述](#3-动态收益概述)
4. [小区收益测试](#4-小区收益测试)
5. [推广收益测试](#5-推广收益测试)
6. [爆破池测试](#6-爆破池测试)
7. [常见问题](#7-常见问题)

---

## 1. 测试环境与时间规则

### 1.1 时间加速规则

| 真实时间 | 逻辑时间 |
|---------|---------|
| **10 分钟** | **1 天** |
| 2.5 分钟 | 06:00 |
| **5.8 分钟** | **14:00** |
| **7.5 分钟** | **18:00** |
| 10 分钟 | 24:00（新一天） |

### 1.2 关键时间点

- **T+1 天** = 下单后等待 **10 分钟**
- **7 天线性释放** = 每 **10 分钟** 释放 1/7，**70 分钟** 全部释放
- **14:00 段结算** = day 开始后 **5.8 分钟**

---

## 2. 合约地址速查

| 合约 | 地址 | 用途 |
|------|------|------|
| InteractionContract | `0x30210D3bA1eDb3F09D853bFA41dFc4fefcd118cD` | 🔄 触发 autoRun，推进奖励流程 |
| PerformanceReward | `0x3D4716687a3D41409830D7F04BD5960957CdB8c2` | 🏘️ 小区收益（7天释放） |
| ReferralReward | `0x9666BbAeA74142403900A06390d95f8E85F75bf9` | 🤝 推广收益（7天释放） |
| BombPool | `0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D` | 💣 爆破池 |
| LCV | `0x36d4bD9b79fA9F4f337EB11a6879c4A8621A377a` | 🎁 奖励代币 |

**区块浏览器**：https://testnet.bscscan.com

---

## 3. 动态收益概述

### 3.1 什么是动态收益？

动态收益包括：
1. **小区收益（PerformanceReward）**：团队业绩奖励
2. **推广收益（ReferralReward）**：直推奖励

### 3.2 动态收益产生流程

```
用户 B 下单 1000U（推荐人是用户 A）
        ↓
    等待 T+1 天（10 分钟）
        ↓
    有人操作触发 autoRun
        ↓
    autoRun 完成以下步骤：
    ├─ triggerDailyRedemption（触发每日赎回）
    ├─ finalizeDay（分配奖励到各模块）
    ├─ compute（计算用户权重）
    └─ notifyDay（设置释放开始时间）
        ↓
    用户 A 可以查看/领取收益
```

### 3.3 释放规则

| 规则 | 说明 |
|------|------|
| 释放方式 | 7 天线性释放，每天 1/7 |
| 测试环境 | 每 10 分钟释放 1/7 |
| 完全释放 | 70 分钟后可领取 100% |

---

## 4. 小区收益测试

### 4.1 测试准备

准备两个账户：
- **用户 A**：有收益的用户（上级）
- **用户 B**：下单的用户（下级）

### 4.2 完整测试流程

#### 步骤 1：建立推荐关系

1. 用户 A 先注册
2. 用户 B 注册时填写用户 A 的地址作为推荐人

#### 步骤 2：用户 B 下单

1. 用户 B 下单 1000 USDT（或任意金额）
2. 记录当前时间

#### 步骤 3：等待 T+1 天

**等待 10 分钟**

#### 步骤 4：触发 autoRun（关键！）

**方法 1：前端操作**
- 任意用户进行一次操作（下单/复投/领取本金）

**方法 2：浏览器合约操作**

1. 打开 InteractionContract：
   - https://testnet.bscscan.com/address/0x30210D3bA1eDb3F09D853bFA41dFc4fefcd118cD#writeProxyContract

2. 连接钱包（点击 Connect to Web3）

3. 找到 `autoRun` 函数，填写参数：
   - maxOps: `15`

4. 点击 Write，确认交易

5. **重复执行 2-3 次**，确保所有步骤完成

#### 步骤 5：检查收益是否产生

1. 打开 PerformanceReward（Read）：
   - https://testnet.bscscan.com/address/0x3D4716687a3D41409830D7F04BD5960957CdB8c2#readProxyContract

2. 先获取当前 day：
   - 打开 InteractionContract Read
   - 调用 `currentDay()`
   - 记录返回的数值（如 2948XXX）

3. 检查 `dayVestingStart`：
   - 参数：上一步获取的 day 值 - 1（因为收益在前一天产生）
   - 如果返回 **非 0**，表示收益已产生 ✅
   - 如果返回 **0**，需要再次执行 autoRun

4. 检查用户可领取金额 `claimableNow`：
   - 参数 1：day 值
   - 参数 2：用户 A 的**合约钱包地址**（不是 EOA）
   - 返回可领取的 LCV 数量

#### 步骤 6：领取收益

**方法 1：前端操作**
- 用户 A 进入"小区锁仓"页面
- 点击"领取"按钮

**方法 2：浏览器合约操作**

1. 打开 PerformanceReward（Write）：
   - https://testnet.bscscan.com/address/0x3D4716687a3D41409830D7F04BD5960957CdB8c2#writeProxyContract

2. 调用 `release` 函数：
   - 参数：day 值

3. 点击 Write，确认交易

### 4.3 释放时间表

假设 T=0 时刻用户 B 下单，用户 A 的小区收益释放：

| 真实时间 | 逻辑天数 | 可领取比例 | 操作 |
|---------|---------|-----------|------|
| 0 分钟 | T | 0% | 用户 B 下单 |
| 10 分钟 | T+1 | 0% | 执行 autoRun |
| 20 分钟 | T+2 | 1/7 (14.3%) | 可领取 |
| 30 分钟 | T+3 | 2/7 (28.6%) | 可领取 |
| 40 分钟 | T+4 | 3/7 (42.9%) | 可领取 |
| 50 分钟 | T+5 | 4/7 (57.1%) | 可领取 |
| 60 分钟 | T+6 | 5/7 (71.4%) | 可领取 |
| 70 分钟 | T+7 | 6/7 (85.7%) | 可领取 |
| **80 分钟** | **T+8** | **100%** | **全部释放** |

### 4.4 验证命令汇总

| 操作 | 合约 | 函数 | 参数 |
|------|------|------|------|
| 获取当前 day | InteractionContract | `currentDay()` | 无 |
| 检查是否可释放 | PerformanceReward | `dayVestingStart(day)` | day 值 |
| 查询可领取金额 | PerformanceReward | `claimableNow(day, wallet)` | day, 合约钱包地址 |
| 领取收益 | PerformanceReward | `release(day)` | day 值 |
| 触发奖励流程 | InteractionContract | `autoRun(maxOps)` | 15 |

---

## 5. 推广收益测试

### 5.1 与小区收益的区别

| 收益类型 | 来源 | 合约 |
|---------|------|------|
| 小区收益 | 整个团队业绩 | PerformanceReward |
| 推广收益 | 直接推荐的下级业绩 | ReferralReward |

### 5.2 测试流程

与小区收益完全相同，只是使用 **ReferralReward** 合约：

- Read：https://testnet.bscscan.com/address/0x9666BbAeA74142403900A06390d95f8E85F75bf9#readProxyContract
- Write：https://testnet.bscscan.com/address/0x9666BbAeA74142403900A06390d95f8E85F75bf9#writeProxyContract

### 5.3 验证命令

| 操作 | 函数 | 参数 |
|------|------|------|
| 检查是否可释放 | `dayVestingStart(day)` | day 值 |
| 查询可领取金额 | `claimableNow(day, wallet)` | day, 合约钱包地址 |
| 领取收益 | `release(day)` | day 值 |

---

## 6. 爆破池测试

### 6.1 爆破池规则

| 时段 | 录入时间范围 | 结算时间 | 瓜分比例 | 瓜分规则 |
|------|-------------|---------|---------|---------|
| 14:00 段 | 00:00~14:00 | 14:00 后 | 32% | 最后10笔按金额加权 |
| 18:00 段 | 00:00~18:00 | 18:00 后 | 32% | 最后10笔按金额加权 |
| 分钟段 | 06:00~24:00 | 24:00 后 | 16% | ≥1000U 订单按时间片 |

**每天结转 20% 到下一天**

### 6.2 测试环境时间对照

| 逻辑时间 | 真实时间（从 day 开始） |
|---------|----------------------|
| 00:00 | 0 分钟 |
| 06:00 | 2.5 分钟 |
| **14:00** | **5.8 分钟** |
| **18:00** | **7.5 分钟** |
| 24:00 | 10 分钟 |

### 6.3 完整测试流程（14:00 段）

#### 步骤 1：获取当前 day

1. 打开 BombPool（Read）：
   - https://testnet.bscscan.com/address/0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D#readProxyContract

2. 调用 `currentDay()`
   - 记录返回值（如 2948XXX）
   - **这是 payoutDay**

#### 步骤 2：确认当前在 14:00 之前

- 如果刚进入新的 day（10 分钟周期刚开始）
- 确保在 **5.8 分钟内**下单

#### 步骤 3：下单进入爆破池

1. 正常在前端下单（任意金额）
2. 下单会自动进入爆破池榜单

#### 步骤 4：检查是否进入榜单

1. 在 BombPool（Read）调用 `seg14OrderCount`：
   - 参数：payoutDay
   - 返回该 day 的 14:00 段订单数

2. 调用 `getUserReverseOrderInfo` 查看你的排名：
   - 参数 1：payoutDay
   - 参数 2：你的 EOA 地址
   - 参数 3：`14`（表示 14:00 段）
   - 返回值说明：
     - hasOrder：是否有订单
     - lastAmountU：你的下单金额
     - reverseRankAll：倒数排名（1=最后一笔）
     - inLast10：是否在最后10笔
     - totalOrdersInSegment：总订单数

#### 步骤 5：等待到 14:00

等待到 day 开始后 **5.8 分钟**。

#### 步骤 6：检查奖池金额

调用 `dayTotalPool(payoutDay)`：
- 返回该 day 的总奖池（LCV，18位小数）
- 如果为 0，需要添加测试数据（见 6.5）

#### 步骤 7：结算 14:00 段

1. 打开 BombPool（Write）：
   - https://testnet.bscscan.com/address/0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D#writeProxyContract

2. 调用 `settleAt14`：
   - 参数：payoutDay
   - 点击 Write，确认交易

3. 如果报错 `BP: too early 14`：
   - 说明还没到 14:00，继续等待

#### 步骤 8：查看中奖结果

调用 `getLast10Before14WithPrize(payoutDay)`：
- 返回最后10笔订单及其奖金
- 字段：wallet, amountU, ts, prizeLCV

#### 步骤 9：领取奖金

1. 调用 `release`：
   - 参数：payoutDay
   - 点击 Write，确认交易

2. 检查 LCV 余额是否增加

### 6.4 18:00 段和分钟段测试

| 时段 | 结算函数 | 结算时间 | 特殊条件 |
|------|---------|---------|---------|
| 14:00 | `settleAt14(day)` | 5.8 分钟后 | 无 |
| 18:00 | `settleAt18(day)` | 7.5 分钟后 | 无 |
| 分钟段 | `settleMinute(day)` | 10 分钟后 | 仅 ≥1000U 订单 |

### 6.5 添加测试奖池（重要！）

如果奖池金额为 0，需要手动添加：

#### 步骤 1：给 BombPool 转 LCV

1. 打开 LCV 合约（Write）：
   - https://testnet.bscscan.com/address/0x36d4bD9b79fA9F4f337EB11a6879c4A8621A377a#writeContract

2. 调用 `transfer`：
   - to: `0x20c3B3e0a85C540db4AF347eB7C2fE0efF83Dc2D`
   - amount: `1000000000000000000000`（= 1000 LCV）

#### 步骤 2：调用 testNotifyDay

1. 先获取 currentDay，然后计算 activityDay = currentDay - 1

2. 打开 BombPool（Write）

3. 调用 `testNotifyDay`：
   - activityDay: 上一步计算的值
   - amountLCV: `1000000000000000000000`（= 1000 LCV）
   - priceU: `100000000000000000`（= 0.1 USDT/LCV）

4. 点击 Write，确认交易

5. 验证：调用 `dayTotalPool(currentDay)` 应该返回 1000...

### 6.6 模拟下单到爆破池（不通过债券）

如果需要快速添加订单到爆破池：

1. 打开 BombPool（Write）

2. 调用 `recordOrder`：
   - user: 要记录订单的 EOA 地址
   - amountU: 订单金额（如 `1000000000000000000000` = 1000 USDT）

3. 点击 Write，确认交易

4. **注意**：这个函数需要 owner 权限或 orderRecorder 权限

### 6.7 验证命令汇总

| 操作 | 函数 | 参数 |
|------|------|------|
| 获取当前 day | `currentDay()` | 无 |
| 获取每天秒数 | `getDaySeconds()` | 无 |
| 查看订单数 | `seg14OrderCount(day)` | day |
| 查看我的排名 | `getUserReverseOrderInfo(day, eoa, segment)` | day, EOA, 14/18/1 |
| 查看奖池金额 | `dayTotalPool(day)` | day |
| 结算 14:00 | `settleAt14(day)` | day |
| 结算 18:00 | `settleAt18(day)` | day |
| 结算分钟段 | `settleMinute(day)` | day |
| 查看中奖名单 | `getLast10Before14WithPrize(day)` | day |
| 领取奖金 | `release(day)` | day |
| 添加测试奖池 | `testNotifyDay(activityDay, amount, price)` | |

---

## 7. 常见问题

### Q1：dayVestingStart 返回 0，收益无法领取？

**原因**：autoRun 没有完成 finalizeDay 和 notifyDay 步骤。

**解决**：
1. 打开 InteractionContract Write
2. 调用 `autoRun(15)`
3. **重复执行 2-3 次**
4. 再检查 dayVestingStart

---

### Q2：autoRun 执行了但收益还是 0？

**原因**：
1. 还没过 T+1 天
2. 没有实际业绩产生

**解决**：
1. 确认下线确实下单了
2. 确认等待了至少 10 分钟
3. 检查 day 值是否正确

---

### Q3：爆破池结算报错 "BP: too early 14"？

**原因**：还没到 14:00 结算时间。

**解决**：
1. 调用 `currentDay()` 获取当前 day
2. 计算 day 开始时间 = day × 600 秒
3. 等待到 day 开始后 5.8 分钟（348 秒）再结算

---

### Q4：爆破池奖池金额为 0？

**原因**：没有通过正常流程（finalizeDay）增加奖池。

**解决**：
1. 先给 BombPool 转 LCV
2. 调用 `testNotifyDay` 添加测试奖池
3. 详见 6.5 节

---

### Q5：页面显示 "暂无数据"？

**原因**：Day 已经变化，数据过期。

**解决**：
1. 10 分钟 = 1 天，数据很快过期
2. 重新操作，在当前 day 进行测试

---

### Q6：如何知道当前是几点（逻辑时间）？

**计算方法**：
1. 调用 `currentDay()` 获取当前 day
2. 调用 `getDaySeconds()` 获取每天秒数（600）
3. 获取当前时间戳
4. 计算：dayStart = day × 600
5. 计算：offset = 当前时间戳 - dayStart
6. 换算：逻辑时间 = offset / 600 × 24 小时

**简单判断**：
- offset < 150 秒 → 06:00 前
- offset < 350 秒 → 14:00 前
- offset < 450 秒 → 18:00 前
- offset < 600 秒 → 24:00 前

---

### Q7：合约钱包地址在哪里查？

1. 打开 AccountManager（Read）：
   - https://testnet.bscscan.com/address/0xE031103E02644757B7b1215Ab7e92f2eB06CAD83#readProxyContract

2. 调用 `getWallet`：
   - 参数：EOA 地址
   - 返回：合约钱包地址

---

## 附录：金额换算

| 显示金额 | 合约参数（18位小数） |
|---------|---------------------|
| 100 | `100000000000000000000` |
| 500 | `500000000000000000000` |
| 1000 | `1000000000000000000000` |
| 0.1 | `100000000000000000` |

---

*文档版本：v3.0*  
*daySeconds：600（10分钟=1天）*  
*更新日期：2026-01-01*
