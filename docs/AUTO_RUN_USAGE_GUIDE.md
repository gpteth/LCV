# 自动结算系统使用指南

## 概述

系统已实现**用户交易自动触发奖励结算**的功能。用户在执行日常交易（下单、复投、领取、卖出）时，会自动推动昨天的奖励计算和分发。

## 快速开始

### 1. 查看当前状态

```bash
# 设置环境变量
export INTERACTION_CONTRACT=0x...
export REWARD_DISTRIBUTOR=0x...
export RPC_URL=https://...

# 运行监控脚本
forge script script/MonitorAutoRun.s.sol:MonitorAutoRun \
  --sig "run()" --rpc-url $RPC_URL
```

### 2. 优化配置（可选）

#### 测试网配置（低 gas）
```bash
forge script script/OptimizeAutoRunConfig.s.sol:OptimizeAutoRunConfig \
  --sig "runTestnet()" --rpc-url $RPC_URL --broadcast --private-key $PRIVATE_KEY
```

#### 主网配置（平衡）
```bash
forge script script/OptimizeAutoRunConfig.s.sol:OptimizeAutoRunConfig \
  --sig "runMainnet()" --rpc-url $RPC_URL --broadcast --private-key $PRIVATE_KEY
```

### 3. 手动触发（如需要）

#### 触发昨天的结算
```bash
# 获取当前 day
CURRENT_DAY=$(cast call $INTERACTION_CONTRACT "currentDay()(uint256)" --rpc-url $RPC_URL)
YESTERDAY=$((CURRENT_DAY - 1))

# 触发结算
cast send $INTERACTION_CONTRACT "autoRunForDay(uint256,uint256)" $YESTERDAY 30 \
  --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

#### 触发所有待处理天数
```bash
cast send $INTERACTION_CONTRACT "autoRun(uint256)" 100 \
  --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

## 触发点说明

### ✅ 已启用的触发点

| 交易类型 | 函数 | 触发方式 | Gas 限制 |
|---------|------|---------|---------|
| 下单 | `BondCore.createBond()` | `_triggerAutoRun()` | 5M |
| 复投 | `BondCore.reinvest()` | `_triggerAutoRun()` | 5M |
| 领取本金 | `BondCore.claimPrincipal()` | `_triggerAutoRun()` | 5M |
| 领取利息 | `BondCore.claimInterest()` | `_triggerAutoRun()` | 5M |
| 跳过复投 | `BondCore.skipReinvest()` | `_triggerAutoRun()` | 5M |
| 卖出 | `InteractionContract.executeSellForWallet()` | `autoRun(3)` | 无限制 |

### 工作原理

```
用户交易
    ↓
_triggerAutoRun()
    ↓
autoRunForDay(day-1, 30)  ← 只处理昨天（T+1）
    ↓
┌─────────────────────────────────────┐
│ 1. triggerDailyRedemption(day)      │ ← 买 LCV 发奖
│ 2. finalizeDay(day)                 │ ← 拆分奖励
│ 3. computeDay() 各模块              │ ← 计算奖励
│ 4. releaseDay() 各模块              │ ← 释放奖励
└─────────────────────────────────────┘
    ↓
用户钱包收到 LCV
```

## 配置参数

### InteractionContract 配置

```solidity
// 可通过 setAutoConfig() 调整
autoRRMaxUsers = 20;      // 推荐奖励：每次处理的最大用户数
autoPRMaxUsers = 20;      // 业绩奖励：每次处理的最大用户数
autoNRMaxHolders = 20;    // 节点奖励：每次处理的最大持有者数
autoReleaseLimit = 50;    // 释放奖励：每次处理的最大钱包数
autoBackDays = 7;         // 回溯天数：处理最近几天的结算
```

### 推荐配置

#### 测试网
- `autoRRMaxUsers`: 10
- `autoPRMaxUsers`: 10
- `autoNRMaxHolders`: 10
- `autoReleaseLimit`: 20
- `autoBackDays`: 3

**特点：** 低 gas，快速测试

#### 主网
- `autoRRMaxUsers`: 20
- `autoPRMaxUsers`: 20
- `autoNRMaxHolders`: 20
- `autoReleaseLimit`: 50
- `autoBackDays`: 7

**特点：** 平衡 gas 和效率

#### 高性能（Keeper）
- `autoRRMaxUsers`: 50
- `autoPRMaxUsers`: 50
- `autoNRMaxHolders`: 50
- `autoReleaseLimit`: 100
- `autoBackDays`: 14

**特点：** 高吞吐量，适合 keeper 脚本

## 监控和调试

### 1. 查看事件日志

```bash
# 查看 AutoRun 事件
cast logs --address $INTERACTION_CONTRACT \
  --event "AutoRun(uint256,uint256)" \
  --from-block latest --to-block latest \
  --rpc-url $RPC_URL

# 查看 DailyRedemptionExecuted 事件
cast logs --address $INTERACTION_CONTRACT \
  --event "DailyRedemptionExecuted(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256)" \
  --from-block latest --to-block latest \
  --rpc-url $RPC_URL

# 查看 DayFinalized 事件
cast logs --address $REWARD_DISTRIBUTOR \
  --event "DayFinalized(uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256,uint256)" \
  --from-block latest --to-block latest \
  --rpc-url $RPC_URL
```

### 2. 检查特定天数状态

```bash
# 检查昨天的状态
forge script script/MonitorAutoRun.s.sol:MonitorAutoRun \
  --sig "checkDay(uint256)" $YESTERDAY --rpc-url $RPC_URL
```

### 3. Gas 消耗分析

```bash
# 运行 gas 报告
forge test --match-test testAutoRun -vvv --gas-report
```

## 常见问题

### Q1: 为什么有些天没有自动结算？

**A:** 可能原因：
1. 当天没有复投（`dailyReinvestU[day] = 0`）
2. 用户交易不足，没有触发 autoRun
3. Gas 不足，结算失败

**解决方案：**
- 手动触发：`cast send $INTERACTION_CONTRACT "autoRunForDay(uint256,uint256)" $DAY 30`
- 运行 keeper 脚本：`keeper/auto_release_day.sh`

### Q2: 如何知道结算是否成功？

**A:** 检查以下状态：
```bash
# 1. 检查是否已兑付
cast call $INTERACTION_CONTRACT "redeemed(uint256)(bool)" $DAY --rpc-url $RPC_URL

# 2. 检查是否已拆分
cast call $REWARD_DISTRIBUTOR "finalized(uint256)(bool)" $DAY --rpc-url $RPC_URL

# 3. 检查奖励余额
cast call $REWARD_DISTRIBUTOR "dayAvailable(uint256)(uint256)" $DAY --rpc-url $RPC_URL
```

### Q3: Gas 消耗太高怎么办？

**A:** 优化方案：
1. 降低配置参数（见上文"推荐配置"）
2. 分批处理：多次调用 `autoRunForDay()`，每次处理一部分
3. 使用 keeper 脚本在 gas price 低时处理

### Q4: 如何确保不漏掉任何一天？

**A:** 多重保障：
1. 用户交易自动触发（主要方式）
2. Keeper 脚本定期检查（备用方式）
3. 前端提示用户手动触发（辅助方式）

## Keeper 脚本

如果用户交易不足以覆盖所有天数，可以运行 keeper 脚本：

```bash
# 进入 keeper 目录
cd keeper

# 配置环境变量
cp env.example .env
# 编辑 .env，设置 RPC_URL, PRIVATE_KEY 等

# 运行自动释放脚本
./auto_release_day.sh
```

## 前端集成

### 1. 显示结算状态

```typescript
// 获取当前 day
const currentDay = await interactionContract.currentDay();

// 检查昨天是否已结算
const yesterday = currentDay - 1;
const redeemed = await interactionContract.redeemed(yesterday);
const finalized = await rewardDistributor.finalized(yesterday);

if (!redeemed || !finalized) {
  // 显示提示：昨天的奖励尚未结算
  // 提供"手动触发"按钮
}
```

### 2. 手动触发按钮

```typescript
// 用户点击"触发结算"按钮
async function triggerSettlement() {
  const currentDay = await interactionContract.currentDay();
  const yesterday = currentDay - 1;
  
  // 调用 autoRunForDay
  const tx = await interactionContract.autoRunForDay(yesterday, 30);
  await tx.wait();
  
  // 显示成功提示
}
```

### 3. 交易前提示

```typescript
// 在用户确认交易前显示
function showTransactionConfirmation() {
  return (
    <div>
      <p>此交易将自动触发昨天的奖励结算</p>
      <p>预估 gas: {estimatedGas}</p>
      <button onClick={confirmTransaction}>确认</button>
    </div>
  );
}
```

## 总结

✅ **自动化：** 用户交易自动触发结算，无需手动操作
✅ **安全性：** 失败不影响主交易，使用 try/catch 保护
✅ **灵活性：** 可配置参数，适应不同场景
✅ **可靠性：** 多重保障（用户交易 + keeper + 手动触发）

系统已经准备就绪，可以投入使用！
