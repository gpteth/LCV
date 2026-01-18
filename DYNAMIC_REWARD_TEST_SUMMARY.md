# 动态奖励系统测试总结

## 已创建的测试工具

### 1. 测试脚本

#### script/TestDynamicReward.s.sol
- **功能**: 查看动态奖励系统状态
- **用途**: 
  - 查看系统状态（当前天数、用户数、活动量）
  - 查看小区奖励状态（奖励池、权重、分配进度）
  - 查看用户奖励详情（小区业绩、加成、可领取金额）
- **运行**: `./test_dynamic_reward.sh status`

#### script/ProcessDynamicReward.s.sol
- **功能**: 执行动态奖励系统的各个步骤
- **用途**:
  - Step 1: 触发每日兑付
  - Step 2: Finalize（拆分奖励）
  - Step 3: 计算权重
  - Step 4: 分配奖励
- **运行**: `./test_dynamic_reward.sh process <day> <batchSize>`

### 2. Shell 脚本

#### test_dynamic_reward.sh
便捷的命令行工具，支持以下操作：

```bash
# 查看当前状态
./test_dynamic_reward.sh status

# 查看指定天数状态
./test_dynamic_reward.sh check <day>

# 触发每日兑付
./test_dynamic_reward.sh trigger <day>

# Finalize（拆分奖励）
./test_dynamic_reward.sh finalize <day>

# 计算权重
./test_dynamic_reward.sh weights <day> <batchSize>

# 分配奖励
./test_dynamic_reward.sh distribute <day> <batchSize>

# 执行完整流程
./test_dynamic_reward.sh process <day> [batchSize]
```

### 3. 文档

#### docs/DYNAMIC_REWARD_TEST_GUIDE.md
完整的测试指南，包括：
- 奖励流程说明
- 使用方法
- 批量处理说明
- 7 天线性释放机制
- 前端查询接口
- 测试场景
- 故障排查

## 测试结果

### 当前状态（2026-01-17）

```
Current Day: 2456448
Total Users: 73
Day Activity U: 0
Day User Count: 0
Daily Reinvest U: 0
RD Available: 0

SmallAreaReward Status:
- Price U: 0
- Total Pool: 0
- Available: 0
- Total Weighted: 0
- Weights Done: false
- Weight Cursor: 0
- Distribute Cursor: 0
- Wallet Count: 0

Test User (0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28):
- Wallet: 0x0DC5b5596c7436f49aC9BC4C6a7c47f4Fc098d5D
- Small Area U: 0
- Bonus Bps: 11000 (V1 等级，110% 加成)
- Entitlement LCV: 0
- Claimable Now: 0
```

### 测试结论

1. ✅ 测试脚本编译成功
2. ✅ 能够正确读取合约状态
3. ✅ 用户等级识别正确（V1 = 11000 bps）
4. ⚠️ 当前没有活跃的奖励（需要先有再投资活动）

## 下一步操作

### 如果要测试完整流程：

1. **创建一些测试数据**（需要有再投资活动）
   ```bash
   # 创建债券或进行其他交易，产生再投资
   ```

2. **触发奖励流程**
   ```bash
   # 获取当前 day
   DAY=$(source .env && forge script script/ProcessDynamicReward.s.sol:ProcessDynamicReward --fork-url "$BSC_TESTNET_RPC" -vv 2>&1 | grep "Current Day:" | awk '{print $3}')
   
   # 执行完整流程
   ./test_dynamic_reward.sh process $DAY 50
   ```

3. **查看结果**
   ```bash
   ./test_dynamic_reward.sh status
   ```

### 如果要测试历史数据：

```bash
# 查看之前有活动的天数
./test_dynamic_reward.sh check 2456440
./test_dynamic_reward.sh check 2456441
./test_dynamic_reward.sh check 2456442
```

## 关键特性

### 1. 等级加成系统
- V0 (>0 USDT): 100%
- V1 (≥1000 USDT): 110%
- V2 (≥3000 USDT): 120%
- V3 (≥5000 USDT): 130%
- V4 (≥7000 USDT): 140%
- V5 (≥10000 USDT): 150%

### 2. 小区业绩计算
- 小区业绩 = 总业绩 - 最大直推业绩
- 加权小区业绩 = 小区业绩 × 等级加成 / 100%

### 3. 奖励分配
- 奖励 = 奖励池 × 加权小区业绩 / 总加权业绩
- 按 7 天线性释放

### 4. 批量处理
- 支持分批计算权重（避免 gas 超限）
- 支持分批分配奖励
- 推荐 batch size: 50

## 合约地址（BSC Testnet）

```json
{
  "SMALL_AREA_REWARD": "0x494e0B721711648210b036c63C0D485a66cfE018",
  "REWARD_DISTRIBUTOR": "0x8cffe15d2bdD6a426d978a800d49a8217505C934",
  "INTERACTION_CONTRACT": "0x0Bc9765c243b2693DF0FE7b9803660af3E90472a",
  "ONCHAIN_REWARDS_CONTROLLER": "0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB",
  "ACCOUNT_MANAGER": "0x800872A84d4F71A10b4e31dEb9A3872233C5a065"
}
```

## 使用示例

### 示例 1: 快速查看状态
```bash
./test_dynamic_reward.sh status
```

### 示例 2: 执行完整流程
```bash
# 假设当前 day = 2456448，使用 batch size = 50
./test_dynamic_reward.sh process 2456448 50
```

### 示例 3: 分步执行（更精细控制）
```bash
DAY=2456448

# Step 1: 触发
./test_dynamic_reward.sh trigger $DAY

# Step 2: Finalize
./test_dynamic_reward.sh finalize $DAY

# Step 3: 计算权重（分批）
./test_dynamic_reward.sh weights $DAY 50
./test_dynamic_reward.sh weights $DAY 50  # 如果用户数 > 50

# Step 4: 分配奖励（分批）
./test_dynamic_reward.sh distribute $DAY 50
./test_dynamic_reward.sh distribute $DAY 50  # 如果用户数 > 50

# 查看结果
./test_dynamic_reward.sh check $DAY
```

## 注意事项

1. **Gas 限制**: 大量用户时需要分批处理
2. **时间配置**: 测试网 1 天 = 720 秒（12 分钟）
3. **线性释放**: 奖励按 7 天线性释放，需要等待
4. **权限控制**: 某些操作需要特定权限（如 trigger、finalize）

## 相关文档

- [docs/DYNAMIC_REWARD_TEST_GUIDE.md](docs/DYNAMIC_REWARD_TEST_GUIDE.md) - 详细测试指南
- [docs/AUTO_RUN_USAGE_GUIDE.md](docs/AUTO_RUN_USAGE_GUIDE.md) - 自动运行系统
- [docs/TRANSACTION_TRIGGER_REWARDS.md](docs/TRANSACTION_TRIGGER_REWARDS.md) - 交易触发奖励
- [src/reward/PerformanceReward.sol](src/reward/PerformanceReward.sol) - 小区奖励合约源码
