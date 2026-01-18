# 动态奖励系统快速指南

## 一句话总结

**动态奖励 = 用户复投利息的 50%，按小区业绩和等级加成分配，7 天线性释放**

## 核心规则（5 分钟速览）

### 1. 奖励来源
```
每天复投利息 → 买 LCV → 分配给各模块
```

### 2. 分配比例
```
总奖励 100%
├─ LP 分配: 15% (打到 LP 地址)
├─ 动态税: 7% (打到税收地址)
├─ 节点奖励: 8%
│  ├─ 小节点: 5%
│  └─ 大节点: 3%
├─ 推广奖励: 15%
│  ├─ 直推: 5%
│  └─ 间推: 10%
├─ 小区业绩: 50% ⭐ (动态奖励)
└─ 炸弹池: 5%
```

### 3. 小区业绩分配公式
```
用户奖励 = 奖励池 × (用户加权小区业绩 / 全网加权小区业绩总和)

其中：
加权小区业绩 = 小区业绩 × 等级加成 / 100%
```

### 4. 等级加成
```
V0 (>0 U):      100%
V1 (≥1000 U):   110%
V2 (≥3000 U):   120%
V3 (≥5000 U):   130%
V4 (≥7000 U):   140%
V5 (≥10000 U):  150%
```

### 5. 释放规则
```
7 天线性释放：
Day 0: 0%
Day 1: 14.3%
Day 2: 28.6%
...
Day 7: 100%
```

## 快速测试（3 个命令）

```bash
# 1. 查看当前状态
./test_dynamic_reward.sh status

# 2. 验证所有规则
./test_dynamic_reward.sh rules

# 3. 处理某天（如果需要）
./test_dynamic_reward.sh process <day> 50
```

## 工作流程

```
用户复投
    ↓
T+1 兑付（买 LCV）
    ↓
拆分奖励（15% LP + 7% 税 + 其他模块）
    ↓
计算权重（小区业绩 × 等级加成）
    ↓
分配奖励（按权重比例）
    ↓
7 天线性释放
    ↓
用户领取
```

## 关键要求

### ✅ 必须满足
1. **有未到期订单**：`activeTotalU > 0`
2. **有小区业绩**：`smallAreaU > 0`
3. **有等级加成**：`bonusBps > 0`

### ❌ 不满足则无奖励
- 订单已到期
- 没有小区业绩
- 等级为 0

## 常用查询

### 查看用户奖励
```bash
cast call $SMALL_AREA_REWARD "getLockOrderExplain(uint256,address)" <day> $USER --rpc-url $RPC_URL
```

### 查看某天状态
```bash
# 是否已兑付
cast call $INTERACTION_CONTRACT "redeemed(uint256)(bool)" <day> --rpc-url $RPC_URL

# 是否已拆分
cast call $REWARD_DISTRIBUTOR "finalized(uint256)(bool)" <day> --rpc-url $RPC_URL

# 权重是否计算完成
cast call $SMALL_AREA_REWARD "weightsDone(uint256)(bool)" <day> --rpc-url $RPC_URL
```

### 查看用户等级
```bash
cast call $ACCOUNT_MANAGER "getLevelBonusBps(address)(uint256)" $USER --rpc-url $RPC_URL
```

## 故障排查

### 问题：用户没有收到奖励

**检查清单**：
1. ✅ 用户有未到期订单？
   ```bash
   cast call $BOND_CORE "activeTotalU(address)(uint256)" $USER --rpc-url $RPC_URL
   ```

2. ✅ 用户有小区业绩？
   ```bash
   cast call $CONTROLLER "smallAreaU(address)(uint256)" $USER --rpc-url $RPC_URL
   ```

3. ✅ 该天已处理完成？
   ```bash
   ./test_dynamic_reward.sh check <day>
   ```

4. ✅ 奖励已释放？
   ```bash
   cast call $SMALL_AREA_REWARD "claimableNow(uint256,address)(uint256)" <day> $WALLET --rpc-url $RPC_URL
   ```

### 问题：某天没有自动处理

**解决方案**：
```bash
# 手动触发处理
./test_dynamic_reward.sh process <day> 50
```

### 问题：比例不对

**验证方法**：
```bash
# 运行规则验证
./test_dynamic_reward.sh rules
```

## 前端集成

### 查询用户奖励
```typescript
const result = await smallAreaReward.getLockOrderExplain(day, userAddress);
console.log({
  wallet: result.userWallet,
  smallAreaU: result.smallAreaU,
  bonusBps: result.bonusBps,
  entitlement: result.entitlementLCV,
  claimed: result.claimedLCV,
  claimable: result.claimableNowLCV,
  vestingStart: result.vestingStartTs
});
```

### 领取奖励
```typescript
// 领取单天奖励
await smallAreaReward.release(day, wallet);

// 领取所有可领取奖励
await smallAreaReward.claimAll(wallet);
```

### 显示释放进度
```typescript
const vestingStart = result.vestingStartTs;
const elapsed = Date.now() / 1000 - vestingStart;
const elapsedDays = Math.floor(elapsed / 86400);
const progress = Math.min(elapsedDays / 7, 1);
console.log(`释放进度: ${(progress * 100).toFixed(1)}%`);
```

## 合约地址速查

```
SmallAreaReward:     0x494e0B721711648210b036c63C0D485a66cfE018
RewardDistributor:   0x8cffe15d2bdD6a426d978a800d49a8217505C934
InteractionContract: 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a
BondCore:            0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0
AccountManager:      0x800872A84d4F71A10b4e31dEb9A3872233C5a065
```

## 下一步

1. **测试环境**：运行 `./test_dynamic_reward.sh rules` 验证所有规则
2. **生产环境**：配置 Keeper 自动处理每日奖励
3. **前端集成**：使用 `getLockOrderExplain` 显示用户奖励
4. **监控**：定期运行 `status` 检查系统状态

## 更多文档

- 详细测试清单：`DYNAMIC_REWARD_TEST_CHECKLIST.md`
- 触发机制说明：`DYNAMIC_REWARD_TRIGGER_MECHANISM.md`
- 测试结果：`DYNAMIC_REWARD_TEST_RESULT.md`
