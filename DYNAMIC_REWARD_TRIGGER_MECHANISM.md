# 动态奖励触发机制详解

## 概述

动态奖励系统采用**懒结算（Lazy Settlement）**模式，通过用户的日常交易自动触发奖励计算和分发，无需依赖中心化的定时任务或 Keeper。

## 触发方式

### 方式 1: 用户交易自动触发 ⭐（主要方式）

用户在执行以下任何交易时，系统会自动触发昨天（T+1）的奖励结算：

#### ✅ BondCore 合约触发点

| 交易类型 | 函数 | 触发方式 | 说明 |
|---------|------|---------|------|
| **下单** | `createBond()` | `_triggerAutoRun()` | 创建新债券时触发 |
| **复投** | `reinvest()` | `_triggerAutoRun()` | 单笔复投时触发 |
| **领取本金** | `claimPrincipal()` | `_triggerAutoRun()` | 领取单笔债券本金时触发 |
| **领取利息** | `claimInterest()` | `_triggerAutoRun()` | 领取单笔债券利息时触发 |
| **批量领取本金** | `claimAllPrincipal()` | `_triggerAutoRun()` | 领取所有债券本金时触发 |
| **批量领取利息** | `claimAllInterest()` | `_triggerAutoRun()` | 领取所有债券利息时触发 |
| **批量领取全部** | `claimAllRewards()` | `_triggerAutoRun()` | 领取所有奖励时触发 |
| **跳过复投** | `skipReinvest()` | `_triggerAutoRun()` | 选择不复投时触发 |

#### ✅ InteractionContract 合约触发点

| 交易类型 | 函数 | 触发方式 | 说明 |
|---------|------|---------|------|
| **卖出** | `executeSellForWallet()` | `autoRun(3)` | 用户卖出 LCV 时触发 |

#### ⚠️ 不触发的交易

| 交易类型 | 函数 | 原因 |
|---------|------|------|
| **批量复投** | `batchReinvest()` | 设计选择：避免 gas 过高 |

### 方式 2: 手动触发（备用方式）

#### 触发昨天的结算
```bash
# 获取当前 day
CURRENT_DAY=$(cast call $INTERACTION_CONTRACT "currentDay()(uint256)" --rpc-url $RPC_URL)
YESTERDAY=$((CURRENT_DAY - 1))

# 触发昨天的结算
cast send $INTERACTION_CONTRACT "autoRunForDay(uint256,uint256)" $YESTERDAY 30 \
  --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

#### 触发所有待处理天数
```bash
# 处理最近 7 天（根据 autoBackDays 配置）
cast send $INTERACTION_CONTRACT "autoRun(uint256)" 100 \
  --rpc-url $RPC_URL --private-key $PRIVATE_KEY
```

### 方式 3: Keeper 脚本（辅助方式）

如果用户交易不足以覆盖所有天数，可以运行 Keeper 脚本：

```bash
cd keeper
./auto_release_day.sh
```

## 触发机制详解

### `_triggerAutoRun()` 函数

```solidity
/// @dev ✅ 优化后的 autoRun：只处理前一天，使用足够的 gas
function _triggerAutoRun() public {
    address ic = interactionContract;
    if (ic == address(0)) return;
    
    // 获取当前 day，只处理 day-1（T+1 规则）
    try IAutoRunLike(ic).currentDay() returns (uint256 dayNow) {
        if (dayNow > 0) {
            // 给足够的 gas（5M），处理昨天的结算
            try IAutoRunLike(ic).autoRunForDay{gas: 5000000}(dayNow - 1, 30) {} 
            catch {}
        }
    } catch {}
}
```

**关键特性：**
- ✅ **只处理昨天**：符合 T+1 结算规则
- ✅ **Gas 限制**：5,000,000 gas，防止耗尽
- ✅ **双层保护**：双层 try/catch，失败不影响主交易
- ✅ **操作限制**：maxOps=30，限制单次操作数量

### `autoRunForDay()` 完整流程

```solidity
function autoRunForDay(uint256 day, uint256 maxOps) public {
    emit AutoRun(day, maxOps);
    
    // Step 1: 触发每日兑付（买 LCV 发奖）
    this.triggerDailyRedemption(day);
    
    // Step 2: Finalize（拆分奖励）
    IRewardDistributorAuto(rdAddr).finalizeDay(day);
    
    // Step 3: 计算推荐奖励
    IReferralRewardAuto(rr).computeDay(day, autoRRMaxUsers);
    
    // Step 4: 计算小区奖励（动态奖励）
    IPerformanceRewardAuto(pr).computeWeights(day, autoPRMaxUsers);
    IPerformanceRewardAuto(pr).distributePending(day, autoPRMaxUsers);
    
    // Step 5: 计算节点奖励
    INodeRewardAuto(nr).computeDay(day, autoNRMaxHolders);
    
    // Step 6: BombPool 结算
    IBombPoolAuto(bp).settleAt14(payoutDay);
    IBombPoolAuto(bp).settleAt18(payoutDay);
    IBombPoolAuto(bp).settleMinute(payoutDay);
    
    // Step 7: 释放奖励到用户钱包
    _releaseRR(rr, day, 2);  // 直推奖励
    _releaseRR(rr, day, 3);  // 间推奖励
    _releasePR(pr, day);     // 小区奖励（动态奖励）⭐
    _releaseNR(nr, day, 0);  // 小节点奖励
    _releaseNR(nr, day, 1);  // 大节点奖励
    _releaseBP(bp, payoutDay); // 炸弹池奖励
}
```

## 动态奖励（小区奖励）触发流程

```
用户交易（下单/复投/领取/卖出）
    ↓
_triggerAutoRun()
    ↓
autoRunForDay(day-1, 30)  ← 只处理昨天（T+1）
    ↓
┌─────────────────────────────────────────────────────────┐
│ Step 1: triggerDailyRedemption(day)                     │
│   - 从 InteractionContract 用 EPH 买 LCV                │
│   - 发给 RewardDistributor                              │
│   - 金额 = dailyReinvestU[day] * LCV_Price              │
├─────────────────────────────────────────────────────────┤
│ Step 2: finalizeDay(day)                                │
│   - 拆分奖励到各模块：                                   │
│     * LP 分配: 15%                                       │
│     * 动态税: 7%                                         │
│     * 节点奖励: 8%                                       │
│     * 推荐奖励: 15%                                      │
│     * 小区奖励: 50% ⭐（动态奖励）                       │
│     * 炸弹池: 5%                                         │
├─────────────────────────────────────────────────────────┤
│ Step 3: computeWeights(day, maxUsers)                   │
│   - 遍历用户，计算加权小区业绩                           │
│   - 公式: weighted = smallAreaU * bonusBps / 10000      │
│   - 支持分批处理（maxUsers=20）                          │
├─────────────────────────────────────────────────────────┤
│ Step 4: distributePending(day, maxUsers)                │
│   - 根据加权小区业绩分配奖励                             │
│   - 公式: reward = pool * weighted / totalWeighted      │
│   - 奖励按 7 天线性释放                                  │
├─────────────────────────────────────────────────────────┤
│ Step 5: releaseDay(day, offset, limit)                  │
│   - 释放奖励到 UserWallet                                │
│   - 支持分批释放（limit=50）                             │
│   - 用户可以立即使用（DAPP 来源）                        │
└─────────────────────────────────────────────────────────┘
    ↓
用户钱包收到 LCV（DAPP 来源）
```

## 配置参数

### InteractionContract 配置

```solidity
// 可通过 setAutoConfig() 调整
autoRRMaxUsers = 20;      // 推荐奖励：每次处理的最大用户数
autoPRMaxUsers = 20;      // 小区奖励：每次处理的最大用户数 ⭐
autoNRMaxHolders = 20;    // 节点奖励：每次处理的最大持有者数
autoReleaseLimit = 50;    // 释放奖励：每次处理的最大钱包数
autoBackDays = 7;         // 回溯天数：处理最近几天的结算
```

### 推荐配置

#### 测试网（低 gas）
```solidity
autoRRMaxUsers = 10;
autoPRMaxUsers = 10;      // 小区奖励
autoNRMaxHolders = 10;
autoReleaseLimit = 20;
autoBackDays = 3;
```

#### 主网（平衡）
```solidity
autoRRMaxUsers = 20;
autoPRMaxUsers = 20;      // 小区奖励
autoNRMaxHolders = 20;
autoReleaseLimit = 50;
autoBackDays = 7;
```

#### 高性能（Keeper）
```solidity
autoRRMaxUsers = 50;
autoPRMaxUsers = 50;      // 小区奖励
autoNRMaxHolders = 50;
autoReleaseLimit = 100;
autoBackDays = 14;
```

## 动态奖励的特殊性

### 1. 小区业绩计算
```
小区业绩 = 总业绩 - 最大直推业绩
```

### 2. 等级加成
```
V0 (>0 USDT):      100% (10000 bps)
V1 (≥1000 USDT):   110% (11000 bps)
V2 (≥3000 USDT):   120% (12000 bps)
V3 (≥5000 USDT):   130% (13000 bps)
V4 (≥7000 USDT):   140% (14000 bps)
V5 (≥10000 USDT):  150% (15000 bps)
```

### 3. 加权小区业绩
```
加权小区业绩 = 小区业绩 × 等级加成 / 100%
```

### 4. 奖励分配
```
用户奖励 = 奖励池 × (用户加权小区业绩 / 总加权小区业绩)
```

### 5. 线性释放
```
可领取金额 = 总应得金额 × min(已过天数 / 7, 1)
```

## 监控和调试

### 查看触发事件
```bash
# 查看 AutoRun 事件
cast logs --address $INTERACTION_CONTRACT \
  --event "AutoRun(uint256,uint256)" \
  --from-block latest --to-block latest \
  --rpc-url $RPC_URL
```

### 检查结算状态
```bash
# 检查是否已兑付
cast call $INTERACTION_CONTRACT "redeemed(uint256)(bool)" $DAY --rpc-url $RPC_URL

# 检查是否已拆分
cast call $REWARD_DISTRIBUTOR "finalized(uint256)(bool)" $DAY --rpc-url $RPC_URL

# 检查小区奖励状态
cast call $SMALL_AREA_REWARD "weightsDone(uint256)(bool)" $DAY --rpc-url $RPC_URL
cast call $SMALL_AREA_REWARD "dayWalletCount(uint256)(uint256)" $DAY --rpc-url $RPC_URL
```

## 常见问题

### Q1: 为什么我的交易会触发奖励结算？

**A:** 这是系统的设计特性。你的交易会顺带处理昨天的奖励结算，帮助整个系统保持最新状态。这个过程：
- ✅ 不会失败（有 try/catch 保护）
- ✅ 不会影响你的主交易
- ✅ Gas 消耗有限制（最多 5M）
- ✅ 对所有用户有益（推动奖励分发）

### Q2: 如果我不想触发结算怎么办？

**A:** 无法跳过，但不用担心：
- 失败不会影响你的交易
- Gas 消耗已经优化
- 这是对整个生态有益的行为

### Q3: 为什么有时候结算会失败？

**A:** 可能原因：
1. 昨天没有复投（`dailyReinvestU[day] = 0`）
2. Gas 不足（虽然有 5M 限制）
3. 合约状态异常

**不用担心：** 失败不会影响你的主交易，系统会在下次交易时重试。

### Q4: 如何知道动态奖励是否已经分发？

**A:** 检查以下状态：
```bash
# 1. 检查权重是否计算完成
cast call $SMALL_AREA_REWARD "weightsDone(uint256)(bool)" $DAY --rpc-url $RPC_URL

# 2. 检查奖励是否分配完成
cast call $SMALL_AREA_REWARD "dayWalletCount(uint256)(uint256)" $DAY --rpc-url $RPC_URL

# 3. 查看你的奖励
cast call $SMALL_AREA_REWARD "getLockOrderExplain(uint256,address)" $DAY $YOUR_ADDRESS --rpc-url $RPC_URL
```

## 前端集成建议

### 1. 交易前提示
```typescript
// 在用户确认交易前显示
function showTransactionConfirmation() {
  return (
    <div>
      <p>此交易将自动触发昨天的奖励结算</p>
      <p>预估 gas: {estimatedGas}</p>
      <p>💡 这对所有用户都有益，不会影响你的交易</p>
      <button onClick={confirmTransaction}>确认</button>
    </div>
  );
}
```

### 2. 显示结算状态
```typescript
// 显示昨天的结算状态
const currentDay = await interactionContract.currentDay();
const yesterday = currentDay - 1;

const redeemed = await interactionContract.redeemed(yesterday);
const finalized = await rewardDistributor.finalized(yesterday);
const weightsDone = await smallAreaReward.weightsDone(yesterday);

if (!redeemed || !finalized || !weightsDone) {
  // 显示：昨天的奖励尚未完全结算
  // 提供"手动触发"按钮
}
```

### 3. 手动触发按钮
```typescript
// 用户点击"触发结算"按钮
async function triggerSettlement() {
  const currentDay = await interactionContract.currentDay();
  const yesterday = currentDay - 1;
  
  const tx = await interactionContract.autoRunForDay(yesterday, 30);
  await tx.wait();
  
  // 显示成功提示
}
```

## 总结

### ✅ 优势
1. **自动化**：用户交易自动触发，无需手动操作
2. **安全性**：失败不影响主交易，使用 try/catch 保护
3. **灵活性**：可配置参数，适应不同场景
4. **可靠性**：多重保障（用户交易 + Keeper + 手动触发）
5. **去中心化**：不依赖中心化的定时任务

### 🎯 动态奖励（小区奖励）
- 占奖励池的 **50%**（最大份额）
- 基于小区业绩和等级加成
- 7 天线性释放
- 自动触发计算和分发

### 📊 触发频率
- 每次用户交易都会触发
- 只处理昨天（T+1）
- 避免重复处理（已处理的天数会跳过）

系统已经准备就绪，可以投入使用！

