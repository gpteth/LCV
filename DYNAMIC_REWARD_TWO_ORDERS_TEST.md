# 动态奖励两单测试指南

## 测试场景

测试动态奖励系统在以下场景下的表现：
1. **第1天**：用户创建第一个债券（reinvest=true）
2. **等待10天**：债券产生再投资收益
3. **第11天**：用户创建第二个债券
4. **验证**：检查第1-10天的动态奖励分配

## 测试目的

验证动态奖励系统能够正确：
- 记录每天的再投资金额
- 计算用户的小区业绩
- 应用动态加成（bonus）
- 分配 LCV 奖励
- 处理奖励的线性释放

## 快速开始

### 方法1：使用便捷脚本

```bash
# 1. 创建第一个债券
./test_two_orders.sh first

# 2. 等待10天（或在测试环境中快进时间）
# 在生产环境：等待10天
# 在测试环境：使用 vm.warp() 快进时间

# 3. 创建第二个债券并检查奖励
./test_two_orders.sh complete

# 4. 查看详细的奖励信息
./test_two_orders.sh check
```

### 方法2：手动执行

#### 步骤1：创建第一个债券

```bash
forge script script/test/TestDynamicRewardTwoOrders.s.sol:TestDynamicRewardTwoOrders \
  --rpc-url $BSC_TESTNET_RPC \
  --broadcast \
  -vvvv
```

**预期输出：**
- Bond ID
- 债券金额：100 USDT
- Reinvest: true
- 当前天数

#### 步骤2：等待10天

在生产环境中，需要等待10天让债券产生再投资收益。

在测试环境中，可以使用时间快进：
```solidity
vm.warp(block.timestamp + 10 days);
```

#### 步骤3：创建第二个债券

```bash
forge script script/test/TestDynamicRewardComplete.s.sol:TestDynamicRewardComplete \
  --rpc-url $BSC_TESTNET_RPC \
  --broadcast \
  -vvvv
```

**预期输出：**
- 过去10天的再投资统计
- 用户在每天的奖励信息
- 新创建的债券信息

#### 步骤4：检查奖励详情

```bash
forge script script/test/TestDynamicRewardFlow.s.sol:TestDynamicRewardFlow \
  --rpc-url $BSC_TESTNET_RPC \
  -vvvv
```

## 处理动态奖励

对于每个有再投资的天数，需要执行以下步骤：

### 1. 触发每日赎回（Trigger）

```bash
./test_dynamic_reward.sh trigger <day>
```

这会：
- 调用 `InteractionContract.triggerDailyRedemption(day)`
- 将再投资金额转换为 LCV
- 将 LCV 分配到 RewardDistributor

### 2. 完成分配（Finalize）

```bash
./test_dynamic_reward.sh finalize <day>
```

这会：
- 调用 `RewardDistributor.finalizeDay(day)`
- 将 LCV 分配给各个奖励模块
- SmallAreaReward 获得其份额

### 3. 计算权重（Compute Weights）

```bash
./test_dynamic_reward.sh weights <day> 50
```

这会：
- 调用 `SmallAreaReward.computeWeights(day, 50)`
- 计算每个用户的小区业绩
- 应用动态加成
- 计算总权重

参数 `50` 是每次处理的最大用户数，可以根据 gas 限制调整。

### 4. 分配奖励（Distribute）

```bash
./test_dynamic_reward.sh distribute <day> 50
```

这会：
- 调用 `SmallAreaReward.distributePending(day, 50)`
- 根据权重分配 LCV 奖励
- 设置线性释放参数

## 验证结果

### 检查用户奖励

使用 `getLockOrderExplain` 查看详细信息：

```solidity
(
    address userWallet,
    uint256 smallAreaU,           // 小区业绩（USDT）
    uint256 bonusBps,             // 动态加成（基点）
    uint256 personalBoostedSmallAreaU,  // 加成后的业绩
    uint256 dayTotalWeightedU,    // 当天总权重
    uint256 rewardU,              // 奖励金额（USDT）
    uint256 entitlementLCV,       // 总奖励（LCV）
    uint256 claimedLCV,           // 已领取（LCV）
    uint256 claimableNowLCV,      // 当前可领取（LCV）
    uint256 vestingStartTs,       // 释放开始时间
    uint256 priceU,               // LCV 价格
    uint256 dayPoolLCV            // 当天奖励池
) = SAR.getLockOrderExplain(day, userAddress);
```

### 关键指标

1. **小区业绩（smallAreaU）**
   - 用户在该天的小区总业绩
   - 单位：USDT（1e18）

2. **动态加成（bonusBps）**
   - 基于业绩的加成比例
   - 单位：基点（1 bps = 0.01%）
   - 例如：500 bps = 5%

3. **加成后业绩（personalBoostedSmallAreaU）**
   - smallAreaU * (10000 + bonusBps) / 10000
   - 用于计算奖励份额

4. **奖励金额（entitlementLCV）**
   - 用户获得的总 LCV 奖励
   - 线性释放180天

5. **可领取金额（claimableNowLCV）**
   - 当前可以领取的 LCV 数量
   - 随时间线性增加

## 预期结果

### 第一个债券（第1天）

- 创建债券：100 USDT
- Reinvest: true
- 开始产生再投资收益

### 第2-10天

- 债券持续产生再投资
- 每天的再投资金额累积
- 用户的小区业绩增长
- 动态加成可能增加

### 第11天（创建第二个债券）

- 创建第二个债券：100 USDT
- 检查第1-10天的奖励：
  - 每天的再投资金额
  - 用户的小区业绩
  - 应用的动态加成
  - 获得的 LCV 奖励

### 奖励分配

对于每个有再投资的天数：
1. 再投资金额转换为 LCV
2. LCV 分配到 SmallAreaReward
3. 根据用户业绩和加成计算权重
4. 按权重分配 LCV
5. 设置180天线性释放

## 故障排查

### 问题1：没有再投资

**症状：** `dailyReinvestU(day)` 返回 0

**原因：**
- 债券还未到期
- 债券的 reinvest 标志为 false
- 债券已被提前赎回

**解决：**
- 等待债券到期
- 确保创建债券时 reinvest=true
- 检查债券状态

### 问题2：无法触发奖励

**症状：** `triggerDailyRedemption` 失败

**原因：**
- 该天已经触发过
- RewardDistributor 没有足够的 LCV
- 权限问题

**解决：**
- 检查 `dayAvailable(day)` 是否已有值
- 确保 RewardDistributor 有足够的 LCV 余额
- 使用正确的账户调用

### 问题3：权重计算失败

**症状：** `computeWeights` 失败或 gas 不足

**原因：**
- 用户数量太多
- maxUsers 参数太大
- 合约状态异常

**解决：**
- 减小 maxUsers 参数（例如从 100 降到 50）
- 分批处理用户
- 检查合约状态

### 问题4：奖励为0

**症状：** `entitlementLCV` 为 0

**原因：**
- 用户没有小区业绩
- 奖励池为空
- 权重计算未完成

**解决：**
- 检查 `smallAreaU` 是否大于 0
- 确认 `dayTotalPool(day)` 有值
- 确保 `weightsDone(day)` 为 true

## 测试脚本说明

### TestDynamicRewardTwoOrders.s.sol

- 创建第一个债券
- 显示债券信息
- 提供后续步骤指引

### TestDynamicRewardComplete.s.sol

- 检查过去10天的再投资
- 显示用户在每天的奖励
- 创建新债券
- 提供处理奖励的命令

### TestDynamicRewardFlow.s.sol

- 查找有再投资的天数
- 显示详细的奖励状态
- 检查用户奖励信息
- 提供下一步操作建议

## 相关文档

- [动态奖励触发机制](./DYNAMIC_REWARD_TRIGGER_MECHANISM.md)
- [动态奖励测试结果](./DYNAMIC_REWARD_TEST_RESULT.md)
- [动态奖励测试总结](./DYNAMIC_REWARD_TEST_SUMMARY.md)
- [测试指南](./docs/DYNAMIC_REWARD_TEST_GUIDE.md)

## 注意事项

1. **时间要求**
   - 债券需要时间到期才能产生再投资
   - 在测试环境可以使用时间快进
   - 在生产环境需要真实等待

2. **Gas 消耗**
   - 权重计算和分配需要较多 gas
   - 建议分批处理用户
   - 根据网络情况调整 maxUsers

3. **奖励释放**
   - 奖励线性释放180天
   - 可以随时领取已释放的部分
   - 未释放的部分不能提前领取

4. **动态加成**
   - 加成基于用户的业绩表现
   - 业绩越高，加成越大
   - 加成影响最终奖励份额
