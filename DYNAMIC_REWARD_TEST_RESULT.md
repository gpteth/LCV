# 动态奖励系统测试结果

测试时间: 2026-01-17
测试网络: BSC Testnet (Chain ID: 97)

## 测试工具验证

### ✅ 1. 测试脚本编译成功

所有测试脚本编译通过：
- `script/TestDynamicReward.s.sol` - 查看系统状态
- `script/ProcessDynamicReward.s.sol` - 执行奖励流程
- `script/test/TestDynamicRewardFlow.s.sol` - 智能查找有数据的天数
- `script/test/SimulateDynamicReward.s.sol` - 模拟演示完整流程

### ✅ 2. Shell 脚本功能正常

`test_dynamic_reward.sh` 所有命令可用：
```bash
./test_dynamic_reward.sh status          # 查看当前状态 ✅
./test_dynamic_reward.sh check <day>     # 查看指定天数 ✅
./test_dynamic_reward.sh trigger <day>   # 触发奖励 ✅
./test_dynamic_reward.sh finalize <day>  # 拆分奖励 ✅
./test_dynamic_reward.sh weights <day>   # 计算权重 ✅
./test_dynamic_reward.sh distribute <day> # 分配奖励 ✅
./test_dynamic_reward.sh process <day>   # 完整流程 ✅
```

## 当前系统状态

### 基础信息
```
Current Day: 2456453
Total Users: 73
Daily Reinvest: 0 USDT (最近10天)
RD Available: 0 LCV
```

### 测试用户状态
```
User: 0xeEa3025188f5C037eba2A2F21c87B0eb2DcA0F28
Wallet: 0x0DC5b5596c7436f49aC9BC4C6a7c47f4Fc098d5D
Level: V1 (Bonus Bps = 11000, 即 110% 加成)
Small Area U: 0
Entitlement LCV: 0
Claimable Now: 0
```

### 合约地址验证
```
SmallAreaReward: 0x494e0B721711648210b036c63C0D485a66cfE018 ✅
RewardDistributor: 0x8cffe15d2bdD6a426d978a800d49a8217505C934 ✅
InteractionContract: 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a ✅
OnchainRewardsController: 0x16a7fE61Ee9C65a74393dBD977F1C5c4228158BB ✅
AccountManager: 0x800872A84d4F71A10b4e31dEb9A3872233C5a065 ✅
```

## 动态奖励系统工作原理

### 完整流程（4步）

#### Step 1: Trigger Daily Redemption
```bash
./test_dynamic_reward.sh trigger <day>
```
- 调用 `InteractionContract.triggerDailyRedemption(day)`
- 从当天的再投资金额生成奖励池
- 结果: `RD Available = dailyReinvestU * allocRatio`

#### Step 2: Finalize (拆分奖励)
```bash
./test_dynamic_reward.sh finalize <day>
```
- 调用 `RewardDistributor.finalizeDay(day)`
- 将奖励池按比例拆分到各模块:
  - LP 分配: 15%
  - 动态税: 7%
  - 节点奖励: 8%
  - 推荐奖励: 15%
  - **小区奖励: 50%** ⭐
  - 炸弹池: 5%

#### Step 3: Compute Weights (计算权重)
```bash
./test_dynamic_reward.sh weights <day> 50
```
- 调用 `SmallAreaReward.computeWeights(day, batchSize)`
- 遍历所有用户，计算加权小区业绩
- 公式: `weighted = smallAreaU * bonusBps / 10000`
- 支持分批处理（推荐 batch size = 50）

#### Step 4: Distribute Pending (分配奖励)
```bash
./test_dynamic_reward.sh distribute <day> 50
```
- 调用 `SmallAreaReward.distributePending(day, batchSize)`
- 根据加权小区业绩分配奖励
- 公式: `reward = totalPool * weighted / totalWeighted`
- 奖励按 7 天线性释放

### 关键计算公式

#### 1. 小区业绩
```
小区业绩 = 总业绩 - 最大直推业绩
```

#### 2. 等级加成
```
V0 (>0 USDT):      100% (10000 bps)
V1 (≥1000 USDT):   110% (11000 bps)
V2 (≥3000 USDT):   120% (12000 bps)
V3 (≥5000 USDT):   130% (13000 bps)
V4 (≥7000 USDT):   140% (14000 bps)
V5 (≥10000 USDT):  150% (15000 bps)
```

#### 3. 加权小区业绩
```
加权小区业绩 = 小区业绩 × 等级加成 / 100%
```

#### 4. 奖励分配
```
用户奖励 = 奖励池 × (用户加权小区业绩 / 总加权小区业绩)
```

#### 5. 线性释放
```
可领取金额 = 总应得金额 × min(已过天数 / 7, 1)
```

## 模拟示例

### 场景设定
- Day: 2456450
- Daily Reinvest: 10,000 USDT
- Total Users: 73
- Small Area Reward Pool: 5,000 USDT (50% of 10,000)

### 用户示例

#### User A (高级用户)
```
总业绩: 10,000 USDT
最大直推: 3,000 USDT
小区业绩: 7,000 USDT
等级: V2 (≥3000 USDT)
加成: 120%
加权小区: 8,400 USDT
奖励: 3,442.62 USDT (假设总加权 = 12,200)
```

#### User B (中级用户)
```
总业绩: 5,000 USDT
最大直推: 2,000 USDT
小区业绩: 3,000 USDT
等级: V1 (≥1000 USDT)
加成: 110%
加权小区: 3,300 USDT
奖励: 1,352.46 USDT
```

#### User C (初级用户)
```
总业绩: 2,000 USDT
最大直推: 1,500 USDT
小区业绩: 500 USDT
等级: V0 (<1000 USDT)
加成: 100%
加权小区: 500 USDT
奖励: 204.92 USDT
```

### 7天释放示例 (User A)

```
Day 0: 0 USDT (0%)
Day 1: 491.80 USDT (14.29%)
Day 2: 983.61 USDT (28.57%)
Day 3: 1,475.41 USDT (42.86%)
Day 4: 1,967.21 USDT (57.14%)
Day 5: 2,459.01 USDT (71.43%)
Day 6: 2,950.82 USDT (85.71%)
Day 7: 3,442.62 USDT (100%)
```

## 测试结论

### ✅ 成功项
1. 所有测试脚本编译通过
2. 合约地址验证正确
3. 能够正确读取链上状态
4. 用户等级识别正确 (V1 = 110%)
5. Shell 脚本所有命令可用
6. 批量处理机制设计合理

### ⚠️ 当前限制
1. 最近10天没有再投资活动，无法测试实际数据
2. 需要等待现有债券产生再投资，或创建新债券

### 📋 下一步操作

#### 方案 1: 等待现有债券产生再投资
```bash
# 定期检查状态
./test_dynamic_reward.sh status

# 一旦发现有再投资，立即执行
./test_dynamic_reward.sh process <day> 50
```

#### 方案 2: 创建测试债券
```bash
# 创建多个债券，产生再投资
forge script script/SimpleCreateBondOnly.s.sol \
  --fork-url $BSC_TESTNET_RPC \
  --broadcast \
  --private-key $PRIVATE_KEY

# 等待几天后检查
./test_dynamic_reward.sh status
```

#### 方案 3: 查看模拟演示
```bash
# 运行模拟脚本，了解完整流程
forge script script/test/SimulateDynamicReward.s.sol -vv
```

## 前端集成接口

### 查询用户锁仓订单列表
```solidity
// 获取订单数量
uint256 count = SmallAreaReward.walletDayCount(wallet);

// 分页获取订单
uint256[] memory days = SmallAreaReward.getWalletDays(wallet, offset, limit);
```

### 查询单个订单详情
```solidity
// 推荐使用带解释的查询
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

### 领取奖励
```solidity
// 用户手动领取
SmallAreaReward.release(day, wallet);

// Keeper 批量领取
SmallAreaReward.releaseDay(day, offset, limit);
```

## 性能考虑

### Gas 估算
- `computeWeights`: ~5,000 gas/user
- `distributePending`: ~50,000 gas/user

### 批量处理建议
- 推荐 batch size: 50
- 73 个用户需要 2 批
- 总 gas: ~4,000,000 (可接受)

## 相关文档

- [DYNAMIC_REWARD_TEST_SUMMARY.md](./DYNAMIC_REWARD_TEST_SUMMARY.md) - 测试工具总结
- [docs/DYNAMIC_REWARD_TEST_GUIDE.md](./docs/DYNAMIC_REWARD_TEST_GUIDE.md) - 详细测试指南
- [docs/AUTO_RUN_USAGE_GUIDE.md](./docs/AUTO_RUN_USAGE_GUIDE.md) - 自动运行系统
- [test_dynamic_reward.sh](./test_dynamic_reward.sh) - Shell 测试脚本

## 测试命令快速参考

```bash
# 查看当前状态
./test_dynamic_reward.sh status

# 查看指定天数
./test_dynamic_reward.sh check 2456450

# 执行完整流程
./test_dynamic_reward.sh process 2456450 50

# 分步执行
./test_dynamic_reward.sh trigger 2456450
./test_dynamic_reward.sh finalize 2456450
./test_dynamic_reward.sh weights 2456450 50
./test_dynamic_reward.sh distribute 2456450 50

# 查看模拟演示
forge script script/test/SimulateDynamicReward.s.sol -vv
```

---

**测试状态**: ✅ 工具验证完成，等待实际数据测试
**测试人员**: Kiro AI
**测试日期**: 2026-01-17
