# 动态奖励系统测试清单

## 测试目标

验证动态奖励系统是否符合以下所有需求：

### ✅ 核心规则

1. **动态奖励来源**：用户复投利息的 50%
2. **触发条件**：必须有未到期的订单才有收益
3. **未发放奖励**：打到项目方固定地址
4. **奖励分配比例**：
   - 节点奖励：8%（小节点 5% + 大节点 3%）
   - 推广奖励：15%（直推 5% + 间推 10%）
   - 小区业绩：50%
   - LP 分配：15%
   - 动态税：7%
5. **释放规则**：7 天线性释放，每天释放 1/7
6. **等级加成系统**：
   - V0 (>0 U): 100%
   - V1 (≥1000 U): 110%
   - V2 (≥3000 U): 120%
   - V3 (≥5000 U): 130%
   - V4 (≥7000 U): 140%
   - V5 (≥10000 U): 150%

## 测试步骤

### 1. 查看当前状态

```bash
./test_dynamic_reward.sh status
```

**预期输出**：
- 显示当前 day
- 显示最近 10 天有复投的天数
- 显示每天的复投金额

### 2. 验证所有规则

```bash
./test_dynamic_reward.sh rules
```

**预期输出**：
- ✅ 规则 1：验证奖励分配比例（50% 小区业绩）
- ✅ 规则 2：验证 LP (15%) 和动态税 (7%)
- ✅ 规则 3：验证小区业绩分配机制
- ✅ 规则 4：验证 7 天线性释放
- ✅ 规则 5：验证等级加成系统
- ✅ 规则 6：验证未到期订单要求

### 3. 处理特定天数

如果发现某天需要处理：

```bash
# 查看该天状态
./test_dynamic_reward.sh check <day>

# 执行完整流程
./test_dynamic_reward.sh process <day> 50
```

## 详细验证项

### 规则 1：动态奖励来源（50%）

**验证方法**：
```bash
# 查看某天的复投金额
cast call $INTERACTION_CONTRACT "dailyReinvestU(uint256)(uint256)" <day> --rpc-url $RPC_URL

# 查看小区奖励池
cast call $SMALL_AREA_REWARD "dayTotalPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
```

**预期结果**：
```
小区奖励池 LCV = (复投金额 U × 50%) / LCV价格
```

### 规则 2：奖励分配比例

**验证方法**：
```bash
# 查看各模块的奖励池
cast call $SMALL_AREA_REWARD "dayTotalPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
cast call $REFERRAL_REWARD "dayDirectPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
cast call $REFERRAL_REWARD "dayIndirectPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
cast call $NODE_REWARD "daySmallPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
cast call $NODE_REWARD "dayBigPool(uint256)(uint256)" <day> --rpc-url $RPC_URL
```

**预期比例**：
- 小区业绩：~50%
- 直推：~5%
- 间推：~10%
- 小节点：~5%
- 大节点：~3%
- LP：15%（已转出）
- 动态税：7%（已转出）

### 规则 3：LP 和动态税

**验证方法**：
```bash
# 查看 LP 接收地址余额
cast call $LCV "balanceOf(address)(uint256)" $LP_RECEIVER --rpc-url $RPC_URL

# 查看动态税接收地址余额
cast call $LCV "balanceOf(address)(uint256)" $TAX_RECEIVER --rpc-url $RPC_URL
```

**预期结果**：
- LP 接收地址应该收到 15% 的 LCV
- 动态税接收地址应该收到 7% 的 LCV

### 规则 4：未到期订单要求

**验证方法**：
```bash
# 查看用户的未到期订单金额
cast call $BOND_CORE "activeTotalU(address)(uint256)" $USER_ADDRESS --rpc-url $RPC_URL

# 查看用户的小区业绩
cast call $CONTROLLER "smallAreaU(address)(uint256)" $USER_ADDRESS --rpc-url $RPC_URL
```

**预期结果**：
- 只有 `activeTotalU > 0` 的用户才能获得奖励
- 小区业绩基于未到期订单计算

### 规则 5：等级加成

**验证方法**：
```bash
# 查看用户等级加成
cast call $ACCOUNT_MANAGER "getLevelBonusBps(address)(uint256)" $USER_ADDRESS --rpc-url $RPC_URL
```

**预期结果**：
| 等级 | 未到期订单金额 | 加成 (bps) |
|------|---------------|-----------|
| V0   | > 0 U         | 10000     |
| V1   | ≥ 1000 U      | 11000     |
| V2   | ≥ 3000 U      | 12000     |
| V3   | ≥ 5000 U      | 13000     |
| V4   | ≥ 7000 U      | 14000     |
| V5   | ≥ 10000 U     | 15000     |

### 规则 6：7 天线性释放

**验证方法**：
```bash
# 查看用户的奖励详情
cast call $SMALL_AREA_REWARD "getLockOrderExplain(uint256,address)" <day> $USER_ADDRESS --rpc-url $RPC_URL
```

**预期结果**：
```
可领取金额 = 总应得金额 × min(已过天数 / 7, 1)
```

**示例**：
- 第 0 天：0/7 = 0%
- 第 1 天：1/7 ≈ 14.3%
- 第 2 天：2/7 ≈ 28.6%
- ...
- 第 7 天：7/7 = 100%

## 测试场景

### 场景 1：新用户创建订单

1. 用户创建订单（100 USDT，reinvest=true）
2. 等待 10 天（触发复投）
3. 验证复投金额记录
4. 验证动态奖励分配

### 场景 2：多用户复投

1. 多个用户创建订单
2. 等待复投触发
3. 验证小区业绩计算
4. 验证等级加成
5. 验证奖励分配比例

### 场景 3：7 天释放

1. 用户获得奖励
2. 每天查看可领取金额
3. 验证线性释放规则
4. 第 7 天验证全部释放

### 场景 4：订单到期

1. 用户订单到期
2. 验证小区业绩扣除
3. 验证后续奖励计算

## 常见问题

### Q1: 如何查看某天是否已处理？

```bash
# 查看是否已兑付
cast call $INTERACTION_CONTRACT "redeemed(uint256)(bool)" <day> --rpc-url $RPC_URL

# 查看是否已拆分
cast call $REWARD_DISTRIBUTOR "finalized(uint256)(bool)" <day> --rpc-url $RPC_URL

# 查看权重是否计算完成
cast call $SMALL_AREA_REWARD "weightsDone(uint256)(bool)" <day> --rpc-url $RPC_URL
```

### Q2: 如何手动触发某天的处理？

```bash
# 方法 1：使用测试脚本
./test_dynamic_reward.sh process <day> 50

# 方法 2：分步执行
./test_dynamic_reward.sh trigger <day>
./test_dynamic_reward.sh finalize <day>
./test_dynamic_reward.sh weights <day> 50
./test_dynamic_reward.sh distribute <day> 50
```

### Q3: 如何查看用户的奖励？

```bash
# 使用 getLockOrderExplain 查询
cast call $SMALL_AREA_REWARD "getLockOrderExplain(uint256,address)" <day> $USER_ADDRESS --rpc-url $RPC_URL
```

返回值说明：
- `userWallet`: 用户钱包地址
- `smallAreaU`: 小区业绩（U）
- `bonusBps`: 等级加成（万分比）
- `personalBoostedSmallAreaU`: 加成后的小区业绩
- `entitlementLCV`: 总应得金额
- `claimedLCV`: 已领取金额
- `claimableNowLCV`: 当前可领取金额
- `vestingStartTs`: 释放开始时间

## 自动化测试

### 运行完整测试套件

```bash
# 1. 查看状态
./test_dynamic_reward.sh status

# 2. 验证所有规则
./test_dynamic_reward.sh rules

# 3. 如果发现需要处理的天数，自动处理
# （从 rules 输出中获取 day）
./test_dynamic_reward.sh process <day> 50
```

### 持续监控

```bash
# 每小时运行一次
*/60 * * * * cd /path/to/project && ./test_dynamic_reward.sh status >> logs/status.log 2>&1

# 每天运行一次规则验证
0 0 * * * cd /path/to/project && ./test_dynamic_reward.sh rules >> logs/rules.log 2>&1
```

## 成功标准

所有以下条件都满足时，测试通过：

- ✅ 复投金额正确记录
- ✅ 奖励分配比例正确（50% 小区业绩）
- ✅ LP 和动态税正确转出（15% + 7%）
- ✅ 节点奖励正确分配（8% = 5% + 3%）
- ✅ 推广奖励正确分配（15% = 5% + 10%）
- ✅ 小区业绩基于未到期订单计算
- ✅ 等级加成正确应用
- ✅ 7 天线性释放正确执行
- ✅ 用户可以正常领取奖励

## 合约地址（BSC Testnet）

```
InteractionContract: 0x0Bc9765c243b2693DF0FE7b9803660af3E90472a
RewardDistributor: 0x8cffe15d2bdD6a426d978a800d49a8217505C934
SmallAreaReward: 0x494e0B721711648210b036c63C0D485a66cfE018
ReferralReward: 0x5FbDB2315678afecb367f032d93F642f64180aa3
NodeReward: 0xe7f1725E7734CE288F8367e1Bb143E90bb3F0512
BondCore: 0x9fE46736679d2D9a65F0992F2272dE9f3c7fa6e0
AccountManager: 0x800872A84d4F71A10b4e31dEb9A3872233C5a065
LCV Token: 0x5FC8d32690cc91D4c39d9d3abcBD16989F875707
LP Receiver: 0x70997970C51812dc3A010C7d01b50e0d17dc79C8
Tax Receiver: 0x3C44CdDdB6a900fa2b585dd299e03d12FA4293BC
```
