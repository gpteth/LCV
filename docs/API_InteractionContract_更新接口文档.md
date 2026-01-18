# InteractionContract 更新接口文档

> 更新日期：2026-01-16  
> 更新内容：修复 `autoRunForDay` gas 耗尽问题，新增 `releaseForDay` 函数

---

## 1) 更新背景

### 问题描述
原 `autoRunForDay(day, maxOps)` 函数在 Step 7 中会循环处理最近 7 天（`autoBackDays`）的 release 操作，每天需要调用 6 个不同的 release 函数，总共约 42 次外部调用，导致 gas 消耗超过区块限制，交易失败（out of gas）。

### 解决方案
1. 移除 `autoRunForDay` 中 Step 7 的历史天数循环，只处理当天的 release
2. 新增 `releaseForDay(uint256 day)` 函数，用于单独补发历史天数的奖励

---

## 2) 合约地址

| 合约 | 地址（BSC Testnet） |
|------|---------------------|
| InteractionContract (Proxy) | `0x0Bc9765c243b2693DF0FE7b9803660af3E90472a` |

---

## 3) 更新后的接口

### 3.1 `autoRunForDay` (已优化)

**用途**：指定 day 的懒结算（permissionless），只处理当天的 compute + release

**函数签名**：
```solidity
function autoRunForDay(uint256 day, uint256 maxOps) public
```

**入参**：
| 参数 | 类型 | 说明 |
|------|------|------|
| `day` | `uint256` | 要处理的 day（建议填 `currentDay() - 1`，即 T+1） |
| `maxOps` | `uint256` | 本次最多执行的操作数（建议 20~30） |

**执行流程**：
1. Step 1: `triggerDailyRedemption(day)` - 触发当天兑付
2. Step 2: `RewardDistributor.finalizeDay(day)` - 拆分奖励到各模块
3. Step 3: `ReferralReward.computeDay(day, maxUsers)` - 计算推荐奖励
4. Step 4: `PerformanceReward.computeWeights/distributePending` - 计算业绩奖励
5. Step 5: `NodeReward.computeDay(day, maxHolders)` - 计算节点奖励
6. Step 6: `BombPool.settleAt14/settleAt18/settleMinute` - 爆破池结算
7. Step 7: **只处理当天的 release**（不再循环历史天数）

**调用示例**：
```javascript
// 前端/Keeper 调用
const dayNow = await interactionContract.currentDay();
const targetDay = dayNow - 1n; // T+1
await interactionContract.autoRunForDay(targetDay, 30);
```

**注意事项**：
- 任何人都可以调用（permissionless）
- 如果 `day` 还没到 T+1 时间，会直接返回不执行
- 内部使用 try/catch，单个步骤失败不会影响其他步骤

---

### 3.2 `releaseForDay` (新增)

**用途**：单独释放某天的奖励到用户钱包（用于补发历史天数）

**函数签名**：
```solidity
function releaseForDay(uint256 day) external
```

**入参**：
| 参数 | 类型 | 说明 |
|------|------|------|
| `day` | `uint256` | 要释放奖励的 day |

**执行内容**：
- ReferralReward: kind 2 (直推) + kind 3 (间推)
- PerformanceReward: 业绩奖励
- NodeReward: kind 0 (小节点) + kind 1 (大节点)
- BombPool: payoutDay = day + 1

**调用示例**：
```javascript
// 补发历史天数的奖励
const historyDay = 2456302n; // 需要补发的历史 day
await interactionContract.releaseForDay(historyDay);
```

**注意事项**：
- 任何人都可以调用（permissionless）
- 可以多次调用同一天，每次会推进一批 offset（分页释放）
- 内部使用 try/catch，单个模块失败不会影响其他模块

---

## 4) 前端调用流程

### 4.1 日常 Keeper 调用（每天执行）

```javascript
async function dailyKeeper() {
  const dayNow = await interactionContract.currentDay();
  const targetDay = dayNow - 1n;
  
  // 执行当天的懒结算（compute + release）
  await interactionContract.autoRunForDay(targetDay, 30);
}
```

### 4.2 补发历史天数（一次性或按需）

```javascript
async function releaseHistoryDays(startDay, endDay) {
  for (let day = startDay; day <= endDay; day++) {
    console.log(`Releasing day ${day}...`);
    await interactionContract.releaseForDay(day);
  }
}

// 示例：补发最近 7 天
const dayNow = await interactionContract.currentDay();
await releaseHistoryDays(dayNow - 7n, dayNow - 1n);
```

### 4.3 前端"帮忙推进"按钮

```javascript
// 用户点击按钮触发
async function helpPushRewards() {
  const dayNow = await interactionContract.currentDay();
  
  // 方式1：只推进昨天
  await interactionContract.autoRunForDay(dayNow - 1n, 20);
  
  // 方式2：补发最近几天的 release
  for (let i = 1n; i <= 3n; i++) {
    await interactionContract.releaseForDay(dayNow - i);
  }
}
```

---

## 5) 现有接口（无变化）

以下接口保持不变，仅供参考：

### 5.1 View 接口

| 函数 | 返回值 | 说明 |
|------|--------|------|
| `currentDay()` | `uint256` | 当前 day（UTC，`block.timestamp/86400`） |
| `dailyReinvestU(uint256 day)` | `uint256` | 该 day 全网复投记账的 U（18 位） |
| `redeemed(uint256 day)` | `bool` | 该 day 是否已兑付 |
| `autoBackDays()` | `uint256` | 自动处理的历史天数（默认 7） |
| `autoRRMaxUsers()` | `uint256` | ReferralReward 每次处理用户数（默认 20） |
| `autoPRMaxUsers()` | `uint256` | PerformanceReward 每次处理用户数（默认 20） |
| `autoNRMaxHolders()` | `uint256` | NodeReward 每次处理持有者数（默认 20） |
| `autoReleaseLimit()` | `uint256` | 每次 release 的分页大小（默认 50） |

### 5.2 TX 接口

| 函数 | 说明 |
|------|------|
| `triggerDailyRedemption(uint256 day)` | T+1 兑付（把复投 U 换成 LCV 发到 RewardDistributor） |
| `autoRun(uint256 maxOps)` | 自动处理最近 N 天的懒结算 |
| `setAutoConfig(...)` | Owner 设置自动配置参数 |

---

## 6) ABI 片段

```json
[
  {
    "inputs": [
      {"internalType": "uint256", "name": "day", "type": "uint256"},
      {"internalType": "uint256", "name": "maxOps", "type": "uint256"}
    ],
    "name": "autoRunForDay",
    "outputs": [],
    "stateMutability": "nonpayable",
    "type": "function"
  },
  {
    "inputs": [
      {"internalType": "uint256", "name": "day", "type": "uint256"}
    ],
    "name": "releaseForDay",
    "outputs": [],
    "stateMutability": "nonpayable",
    "type": "function"
  },
  {
    "inputs": [],
    "name": "currentDay",
    "outputs": [
      {"internalType": "uint256", "name": "", "type": "uint256"}
    ],
    "stateMutability": "view",
    "type": "function"
  },
  {
    "inputs": [
      {"internalType": "uint256", "name": "day", "type": "uint256"}
    ],
    "name": "dailyReinvestU",
    "outputs": [
      {"internalType": "uint256", "name": "", "type": "uint256"}
    ],
    "stateMutability": "view",
    "type": "function"
  },
  {
    "inputs": [
      {"internalType": "uint256", "name": "day", "type": "uint256"}
    ],
    "name": "redeemed",
    "outputs": [
      {"internalType": "bool", "name": "", "type": "bool"}
    ],
    "stateMutability": "view",
    "type": "function"
  }
]
```

---

## 7) 错误处理

| 错误信息 | 原因 | 解决方案 |
|----------|------|----------|
| `IC: too early` | 还没到 T+1 时间 | 等待到第二天再调用 |
| `IC: no reinvest U` | 当天没有复投记录 | 正常情况，无需处理 |
| `IC: already redeemed` | 该天已经兑付过 | 正常情况，无需重复调用 |
| `out of gas` | gas 不足 | 减少 `maxOps` 参数，或分多次调用 |

---

## 8) 升级后的使用建议

1. **日常 Keeper**：每天调用 `autoRunForDay(dayNow-1, 30)` 即可
2. **补发历史**：对于之前失败的天数，单独调用 `releaseForDay(day)` 补发
3. **Gas 优化**：如果用户数量很多，可以多次调用 `releaseForDay` 分批释放
4. **监控**：关注 `AutoRun` 事件，确认每天的懒结算是否成功执行
