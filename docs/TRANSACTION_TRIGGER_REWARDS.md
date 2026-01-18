# 用户交易触发奖励系统 - 实现说明

## 概述

你的系统已经实现了**在用户执行交易时自动触发奖励系统**的机制。这是一个"懒结算"（Lazy Settlement）模式，通过用户的日常交易来推动奖励计算和分发，无需依赖中心化的定时任务。

## 当前实现

### 1. 触发点

系统在以下用户交易中会自动触发奖励结算：

#### ✅ 已启用的触发点：

1. **卖出交易** (`InteractionContract.executeSellForWallet`)
   - 用户通过 UserWallet 卖出 LCV 时
   - 调用 `autoRun(3)` 处理最近几天的结算
   - 使用 low-level call，失败不影响卖出

2. **复投** (`BondCore.reinvest`)
   - 用户复投债券利息时
   - 调用 `_triggerAutoRun()` 处理昨天的结算
   - 使用 try/catch，失败不影响复投

3. **领取本金** (`BondCore.claimPrincipal`)
   - 用户领取债券本金时
   - 调用 `_triggerAutoRun()`

4. **领取利息** (`BondCore.claimInterest`)
   - 用户领取债券利息时
   - 调用 `_triggerAutoRun()`

5. **跳过复投** (`BondCore.skipReinvest`)
   - 用户选择跳过某阶段复投时
   - 调用 `_triggerAutoRun()`

#### ⚠️ 未启用的触发点：

1. **下单** (`BondCore.createBond`)
   - 目前已注释掉 `_triggerAutoRun()` 调用
   - 原因：担心 gas 消耗过高
   - **建议：重新启用**（见下文优化建议）

### 2. 核心机制

#### `_triggerAutoRun()` 函数
```solidity
function _triggerAutoRun() public {
    address ic = interactionContract;
    if (ic == address(0)) return;
    
    // 获取当前 day，只处理 day-1（T+1 规则）
    try IAutoRunLike(ic).currentDay() returns (uint256 dayNow) {
        if (dayNow > 0) {
            // 给足够的 gas（5M），处理昨天的结算
            try IAutoRunLike(ic).autoRunForDay{gas: 5000000}(dayNow - 1, 30) {} catch {}
        }
    } catch {}
}
```

**特点：**
- 只处理昨天（day-1），符合 T+1 结算规则
- 限制 gas 为 5M，防止耗尽
- 双层 try/catch，确保失败不影响主交易
- maxOps=30，限制单次操作数量

#### `autoRunForDay()` 函数
```solidity
function autoRunForDay(uint256 day, uint256 maxOps) public {
    // Step 1: 触发每日兑付（买 LCV 发奖）
    this.triggerDailyRedemption(day);
    
    // Step 2: 拆分奖励（LP 15% / 动态税 7% / 各模块）
    IRewardDistributorAuto(rdAddr).finalizeDay(day);
    
    // Step 3-5: 计算各模块奖励
    IReferralRewardAuto(rr).computeDay(day, autoRRMaxUsers);
    IPerformanceRewardAuto(pr).computeWeights(day, autoPRMaxUsers);
    IPerformanceRewardAuto(pr).distributePending(day, autoPRMaxUsers);
    INodeRewardAuto(nr).computeDay(day, autoNRMaxHolders);
    
    // Step 6: BombPool 结算
    IBombPoolAuto(bp).settleAt14(payoutDay);
    IBombPoolAuto(bp).settleAt18(payoutDay);
    IBombPoolAuto(bp).settleMinute(payoutDay);
    
    // Step 7: 释放奖励到用户钱包
    _releaseRR(rr, day, 2); // 直推
    _releaseRR(rr, day, 3); // 间推
    _releasePR(pr, day);    // 业绩
    _releaseNR(nr, day, 0); // 小节点
    _releaseNR(nr, day, 1); // 大节点
    _releaseBP(bp, payoutDay); // 炸弹池
}
```

### 3. 奖励流程

```
用户交易（卖出/复投/领取）
    ↓
_triggerAutoRun()
    ↓
autoRunForDay(day-1, 30)
    ↓
┌─────────────────────────────────────┐
│ 1. triggerDailyRedemption(day)      │ ← 用 EPH 买 LCV，发给 RewardDistributor
│ 2. finalizeDay(day)                 │ ← 拆分奖励：LP/税/各模块
│ 3. computeDay() 各模块              │ ← 计算用户应得奖励
│ 4. releaseDay() 各模块              │ ← 释放奖励到 UserWallet
└─────────────────────────────────────┘
    ↓
用户钱包收到 LCV（DAPP 来源）
```

## 优化建议

### 1. ✅ 重新启用 `createBond` 的 autoRun

**当前状态：** 已注释
**建议：** 重新启用

**理由：**
- 下单是高频操作，是触发结算的好时机
- 已有 gas 限制（5M）和 try/catch 保护
- 失败不会影响下单本身

**实现：**
```solidity
// 在 BondCore.createBond() 末尾添加
accountManager.updateLevelOnOrder(msg.sender, activeTotalU[msg.sender]);

// ✅ A方案：下单也顺带推进"昨天"的懒结算（）
_triggerAutoRun();
```

### 2. 🔧 优化 gas 消耗

**当前配置：**
- `autoRRMaxUsers = 20`
- `autoPRMaxUsers = 20`
- `autoNRMaxHolders = 20`
- `autoReleaseLimit = 50`
- `autoBackDays = 7`

**建议：**
- 根据实际用户数量动态调整
- 测试网可以设置更小的值（如 10/10/10/20/3）
- 主网根据 gas price 和用户数量调整

### 3. 📊 添加监控事件

**建议添加：**
```solidity
event AutoRunTriggered(
    address indexed caller,
    string indexed action,  // "sell", "reinvest", "claim", etc.
    uint256 day,
    bool success
);
```

**用途：**
- 监控哪些交易触发了结算
- 统计成功率
- 发现 gas 不足的情况

### 4. 🎯 前端优化

**建议：**
1. 在交易确认前提示用户："此交易将顺带处理昨天的奖励结算"
2. 显示预估 gas 消耗（主交易 + 结算）
3. 提供"跳过结算"选项（高级用户）

### 5. 🔄 备用方案

**如果用户交易不足以覆盖所有天数：**

1. **Keeper 脚本**（已有）
   - `keeper/auto_release_day.sh`
   - 定期调用 `autoRunForDay()`

2. **前端主动触发**
   - 提供"手动结算"按钮
   - 用户可以主动触发某天的结算

3. **激励机制**
   - 给触发结算的用户小额奖励
   - 鼓励用户主动触发

## 测试建议

### 1. Gas 消耗测试
```bash
# 测试不同场景的 gas 消耗
forge test --match-test testAutoRunGas -vvv --gas-report
```

### 2. 失败场景测试
```solidity
// 测试 autoRun 失败不影响主交易
function testAutoRunFailureDoesNotBlockTransaction() public {
    // 1. 设置 InteractionContract 为无效地址
    // 2. 执行 createBond
    // 3. 验证下单成功
    // 4. 验证 autoRun 失败但不 revert
}
```

### 3. 并发测试
```solidity
// 测试多个用户同时触发结算
function testConcurrentAutoRun() public {
    // 1. 多个用户同时下单/复投
    // 2. 验证结算只执行一次
    // 3. 验证所有交易都成功
}
```

## 配置参数

### InteractionContract
```solidity
// 可通过 setAutoConfig() 调整
autoRRMaxUsers = 20;      // 推荐奖励：每次处理的最大用户数
autoPRMaxUsers = 20;      // 业绩奖励：每次处理的最大用户数
autoNRMaxHolders = 20;    // 节点奖励：每次处理的最大持有者数
autoReleaseLimit = 50;    // 释放奖励：每次处理的最大钱包数
autoBackDays = 7;         // 回溯天数：处理最近几天的结算
```

### BondCore
```solidity
// _triggerAutoRun() 中的配置
gas: 5000000              // 给结算分配的 gas
maxOps: 30                // 单次最大操作数
```

## 总结

✅ **已实现：** 用户交易自动触发奖励系统
✅ **已保护：** 失败不影响主交易
✅ **已优化：** Gas 限制和操作数限制
⚠️ **待优化：** 重新启用 createBond 的触发
📊 **待完善：** 监控和统计

你的系统设计得很好，已经实现了核心的"懒结算"机制。只需要重新启用 `createBond` 的触发，并根据实际情况调整参数，就可以达到最佳效果。
