# 动态奖励系统测试指南

## 概述

动态奖励系统（小区奖励）是 LCV 项目的核心奖励机制之一，基于用户的小区业绩和等级加成进行奖励分配。

## 测试脚本

### 1. TestDynamicReward.s.sol
查看动态奖励系统的当前状态，包括：
- 系统状态（当前天数、用户数、活动量等）
- 小区奖励状态（奖励池、权重、分配进度等）
- 用户奖励详情（小区业绩、加成、可领取金额等）

### 2. ProcessDynamicReward.s.sol
执行动态奖励系统的各个步骤：
- Step 1: 触发每日兑付（triggerDailyRedemption）
- Step 2: Finalize（拆分奖励到各模块）
- Step 3: 计算权重（computeWeights）
- Step 4: 分配奖励（distributePending）

### 3. test_dynamic_reward.sh
便捷的 Shell 脚本，封装了常用的测试命令。

## 使用方法

### 查看当前状态

```bash
# 方法 1: 使用 Shell 脚本
./test_dynamic_reward.sh status

# 方法 2: 直接使用 forge
source .env
forge script script/TestDynamicReward.s.sol:TestDynamicReward \
    --fork-url "$BSC_TESTNET_RPC" \
    -vv
```

### 查看指定天数状态

```bash
# 查看 day 2456448 的状态
./test_dynamic_reward.sh check 2456448
```

### 执行完整奖励流程

```bash
# 执行 day 2456448 的完整流程（batch size = 50）
./test_dynamic_reward.sh process 2456448 50
```

### 分步执行

如果需要更精细的控制，可以分步执行：

```bash
# Step 1: 触发每日兑付
./test_dynamic_reward.sh trigger 2456448

# Step 2: Finalize（拆分奖励）
./test_dynamic_reward.sh finalize 2456448

# Step 3: 计算权重（batch size = 50）
./test_dynamic_reward.sh weights 2456448 50

# Step 4: 分配奖励（batch size = 50）
./test_dynamic_reward.sh distribute 2456448 50
```

## 奖励流程说明

### 1. 触发每日兑付（Trigger）
- 调用 `InteractionContract.triggerDailyRedemption(day)`
- 生成当天的奖励池
- 奖励池金额 = 当天再投资金额 * 分配比例

### 2. Finalize（拆分奖励）
- 调用 `RewardDistributor.finalizeDay(day)`
- 将奖励池按比例拆分到各个奖励模块：
  - LP 分配: 15%
  - 动态税: 7%
  - 节点奖励: 8%
  - 推荐奖励: 15%
  - 小区奖励: 50%
  - 炸弹池: 5%

### 3. 计算权重（Compute Weights）
- 调用 `SmallAreaReward.computeWeights(day, maxUsers)`
- 遍历所有用户，计算加权小区业绩
- 加权公式：`weighted = smallAreaU * bonusBps / 10000`
- 等级加成（bonusBps）：
  - V0 (>0 USDT): 100% (10000 bps)
  - V1 (≥1000 USDT): 110% (11000 bps)
  - V2 (≥3000 USDT): 120% (12000 bps)
  - V3 (≥5000 USDT): 130% (13000 bps)
  - V4 (≥7000 USDT): 140% (14000 bps)
  - V5 (≥10000 USDT): 150% (15000 bps)

### 4. 分配奖励（Distribute Pending）
- 调用 `SmallAreaReward.distributePending(day, maxUsers)`
- 根据加权小区业绩分配奖励
- 分配公式：`reward = totalPool * weighted / totalWeighted`
- 奖励按 7 天线性释放

## 批量处理（Batch Processing）

由于用户数量可能很多，权重计算和奖励分配需要分批处理：

- **推荐 batch size**: 50
- **Gas 估算**:
  - computeWeights: ~5000 gas/user
  - distributePending: ~50000 gas/user

示例：
```bash
# 73 个用户，使用 batch size = 50
# 第一批处理 50 个用户
./test_dynamic_reward.sh weights 2456448 50

# 第二批处理剩余 23 个用户
./test_dynamic_reward.sh weights 2456448 50
```

## 7 天线性释放

小区奖励采用 7 天线性释放机制：

- Day 0: 不可领取
- Day 1: 可领取 1/7
- Day 2: 可领取 2/7
- ...
- Day 7: 可领取 7/7（全部）

用户可以通过以下方式领取：
1. 手动调用 `SmallAreaReward.release(day, wallet)`
2. Keeper 自动调用 `SmallAreaReward.releaseDay(day, offset, limit)`

## 前端查询接口

### 查询用户锁仓订单列表
```solidity
// 获取用户有多少个锁仓订单
uint256 count = SmallAreaReward.walletDayCount(wallet);

// 分页获取订单列表（day 数组）
uint256[] memory days = SmallAreaReward.getWalletDays(wallet, offset, limit);
```

### 查询单个锁仓订单详情
```solidity
// 方法 1: 基础查询
(
    uint256 entitlementLCV,
    uint256 claimedLCV,
    uint256 claimableNowLCV,
    uint256 vestingStartTs,
    uint256 priceU,
    uint256 dayPoolLCV,
    uint256 dayTotalWeightedU
) = SmallAreaReward.getLockOrder(day, wallet);

// 方法 2: 带解释字段的查询（推荐）
(
    address userWallet,
    uint256 smallAreaU,
    uint256 bonusBps,
    uint256 personalBoostedSmallAreaU,
    uint256 dayTotalWeightedU,
    uint256 rewardU,
    uint256 entitlementLCV,
    uint256 claimedLCV,
    uint256 claimableNowLCV,
    uint256 vestingStartTs,
    uint256 priceU,
    uint256 dayPoolLCV
) = SmallAreaReward.getLockOrderExplain(day, userEOA);
```

## 测试场景

### 场景 1: 查看系统状态
```bash
./test_dynamic_reward.sh status
```

预期输出：
- 当前天数
- 总用户数
- 当天活动量
- 奖励池状态
- 用户奖励详情

### 场景 2: 执行完整流程
```bash
# 假设当前 day = 2456448
./test_dynamic_reward.sh process 2456448 50
```

预期结果：
- Step 1: 触发成功，RD Available > 0
- Step 2: Finalize 成功，SAR Pool > 0
- Step 3: 权重计算完成，Total Weighted > 0
- Step 4: 奖励分配完成，Wallet Count > 0

### 场景 3: 查看用户奖励
```bash
# 查看测试用户的奖励详情
./test_dynamic_reward.sh status
```

查看输出中的 "User Reward Details" 部分：
- Small Area U: 用户的小区业绩
- Bonus Bps: 等级加成
- Boosted Small Area: 加权小区业绩
- Entitlement LCV: 总应得金额
- Claimable Now: 当前可领取金额

## 故障排查

### 问题 1: RD Available = 0
**原因**: 当天没有触发每日兑付
**解决**: 运行 `./test_dynamic_reward.sh trigger <day>`

### 问题 2: SAR Pool = 0
**原因**: 没有执行 Finalize
**解决**: 运行 `./test_dynamic_reward.sh finalize <day>`

### 问题 3: Weights Done = false
**原因**: 权重计算未完成
**解决**: 运行 `./test_dynamic_reward.sh weights <day> 50`

### 问题 4: Distribute Cursor < Total Users
**原因**: 奖励分配未完成
**解决**: 运行 `./test_dynamic_reward.sh distribute <day> 50`

### 问题 5: Claimable Now = 0
**原因**: 
1. 用户没有小区业绩
2. 奖励还在锁仓期（未满 24 小时）
3. 已经全部领取

**解决**: 
1. 检查用户的 Small Area U
2. 检查 Vesting Start 时间
3. 检查 Claimed LCV vs Entitlement LCV

## 相关合约

- **SmallAreaReward**: `0x494e0B721711648210b036c63C0D485a66cfE018`
- **RewardDistributor**: `0x8cffe15d2bdD6a426d978a800d49a8217505C934`
- **InteractionContract**: `0x0Bc9765c243b2693DF0FE7b9803660af3E90472a`
- **OnchainRewardsController**: `0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB`
- **AccountManager**: `0x800872A84d4F71A10b4e31dEb9A3872233C5a065`

## 参考文档

- [AUTO_RUN_USAGE_GUIDE.md](./AUTO_RUN_USAGE_GUIDE.md) - 自动运行系统使用指南
- [TRANSACTION_TRIGGER_REWARDS.md](./TRANSACTION_TRIGGER_REWARDS.md) - 交易触发奖励文档
- [API_Performance_业绩统计前端接口文档.md](./API_Performance_业绩统计前端接口文档.md) - 业绩统计接口文档
