# LCV 项目开发与测试计划

> **核心原则：开发一个模块 → 立即测试 → 验收通过 → 下一个模块**

---

## 📋 项目总览

### 总体目标
开发完整的 LCV DeFi 项目，包含双代币系统、债券机制、节点奖励和动态收益分配。

### 开发周期
- **总时长**: 12-16 周（3-4个月）
- **合约数量**: 21 个核心合约
- **代码量**: 预计 6000-8000 行 Solidity
- **测试覆盖**: 目标 >80%

### 当前进度
- ✅ **Milestone 1**: 已完成并部署到测试网
- ✅ **Milestone 2**: 核心合约已完成（待测试）
- ⏳ **Milestone 3-6**: 待开发

---

## 🎯 开发-测试交替策略

### 工作流程
```
开发模块 A
    ↓
编写单元测试
    ↓
运行测试 & 修复 bug
    ↓
部署到测试网
    ↓
手动验证功能
    ↓
✅ 验收通过
    ↓
开始开发模块 B
```

### 每个模块的交付标准
- [ ] 代码编译通过（无 error）
- [ ] 单元测试覆盖率 >70%
- [ ] 所有测试通过
- [ ] 部署到测试网成功
- [ ] 手动测试通过
- [ ] 文档更新完成

---

## 📅 详细开发计划

---

## ✅ Milestone 1: 基础代币层（已完成）

### 🎯 目标
建立代币基础设施和价格预言机

### 📦 合约清单
1. EPHToken.sol（ERC20）
2. LCVToken.sol（ERC20 + 税收）
3. Treasury.sol（国库）
4. PriceOracle.sol（价格查询）

### ✅ 完成状态
- ✅ 开发完成
- ✅ 编译通过
- ✅ 部署到测试网
- ✅ 基础功能验证
- ⏳ 缺少：单元测试

### 📝 遗留任务
```
[ ] 补充单元测试（可选）
    - EPHToken: 转账、批量转账
    - LCVToken: 税收机制、白名单
    - Treasury: 资金管理
    - PriceOracle: 价格查询
```

---

## ✅ Milestone 2: UserWallet 层（核心合约已完成）

### 🎯 目标
实现用户钱包和资金隔离

### 📦 合约清单
1. UserWallet.sol（UUPS 可升级）
2. UserWalletFactory.sol（ERC1967 代理）
3. IUserWallet.sol（接口）

### 📊 当前状态
- ✅ 开发完成
- ✅ 编译通过
- ⏳ 单元测试（待完成）
- ⏳ 部署到测试网（待完成）

### 📝 待办任务（1-2天）

#### Day 1: 单元测试
```
Morning (4h):
[ ] 创建 test/account/UserWallet.t.sol
    [ ] 测试初始化
    [ ] 测试 EPH 存取
    [ ] 测试 LCV 存取
    [ ] 测试 DAPP 来源追踪
    [ ] 测试加权平均成本计算

Afternoon (4h):
[ ] 继续测试
    [ ] 测试授权管理
    [ ] 测试内部利息/收益 U 余额（internalInterestU）
    [ ] 测试紧急提取
    [ ] 测试升级功能
    [ ] 测试权限控制
```

#### Day 2: Factory测试 & 部署
```
Morning (2h):
[ ] 创建 test/account/UserWalletFactory.t.sol
    [ ] 测试创建钱包
    [ ] 测试批量创建
    [ ] 测试钱包查询
    [ ] 测试更新实现
    [ ] 测试 gas 消耗

Afternoon (2h):
[ ] 部署到测试网
    [ ] 创建部署脚本
    [ ] 部署实现合约
    [ ] 部署工厂合约
    [ ] 创建测试钱包
    [ ] 验证功能

Evening (2h):
[ ] 集成测试
    [ ] 与 EPHToken 集成
    [ ] 与 LCVToken 集成
    [ ] 完整资金流测试
[ ] 文档更新
```

### ✅ 验收标准
- [ ] 所有单元测试通过
- [ ] 测试覆盖率 >70%
- [ ] 部署到测试网成功
- [ ] 能成功创建钱包
- [ ] 能存取 EPH/LCV
- [ ] 授权管理正常
- [ ] 升级功能正常

---

## ⏳ Milestone 3: Account & NodeManager 层

### 🎯 目标
实现账号管理和节点系统

### 📦 合约清单
1. AccountManager.sol（账号注册、推荐树）
2. NodeManager.sol（节点购买、税收分配）

### 📅 预计时间：2 周

---

### Week 1: AccountManager

#### Day 1-2: 开发 AccountManager.sol
```
功能清单:
[ ] 账号注册
    - register(address referrer)
    - 自动创建 UserWallet
    - 构建推荐关系树
    
[ ] 账号修改（迁移）
    - updateAccount(oldAccount, newAccount)
    - 迁移推荐关系
    - 迁移节点份数
    - 转移 UserWallet 所有权
    
[ ] 历史数据同步
    - syncHistoricalAccounts(address[], address[])
    - 批量导入
    - 时间锁保护
    
[ ] 查询函数
    - getReferrer(address)
    - getReferrals(address)
    - getAccount(address)
```

#### Day 3: 测试 AccountManager
```
单元测试 (4-6h):
[ ] test/account/AccountManager.t.sol
    [ ] 测试注册流程
    [ ] 测试推荐关系
    [ ] 测试账号迁移
    [ ] 测试历史数据同步
    [ ] 测试权限控制
    [ ] 测试边界条件

集成测试 (2h):
[ ] 与 UserWalletFactory 集成
[ ] 验证自动创建钱包
[ ] 验证推荐树正确性
```

#### Day 4: 部署 & 验证
```
部署 (2h):
[ ] 部署 AccountManager
[ ] 配置依赖（Factory、NodeManager）
[ ] 测试注册流程

验证 (2h):
[ ] 手动注册账号
[ ] 验证推荐关系
[ ] 验证钱包创建
[ ] 测试账号迁移

文档 (2h):
[ ] 更新部署文档
[ ] 记录测试网地址
[ ] 编写使用说明
```

---

### Week 2: NodeManager

#### Day 5-6: 开发 NodeManager.sol
```
功能清单:
[ ] 节点配置
    - 大节点：价格、供应量、权重
    - 小节点：价格、供应量、权重
    
[ ] 节点购买（链上）
    - buyNode(NodeType, shares)
    - 支付 EPH
    - 记录份数
    
[ ] 节点购买（法币）
    - grantNodeFromFiat(user, type, shares, orderId)
    - 仅记录份数
    - 订单去重
    
[ ] 节点转移
    - transferNodeShares(from, to, type, shares)
    - 用于账号迁移
    
[ ] 税收分配
    - distributeTax(amount)
    - 加权分配
    - 延迟发放（claim）
    
[ ] 历史数据同步
    - syncHistoricalNodes(address[], uint256[], uint256[])
```

#### Day 7: 测试 NodeManager
```
单元测试 (4-6h):
[ ] test/account/NodeManager.t.sol
    [ ] 测试节点配置
    [ ] 测试链上购买
    [ ] 测试法币购买
    [ ] 测试节点转移
    [ ] 测试税收分配
    [ ] 测试加权计算
    [ ] 测试历史同步

集成测试 (2h):
[ ] 与 LCVToken 集成
[ ] 测试税收接收
[ ] 测试分配逻辑
```

#### Day 8: 部署 & 验收
```
部署 (2h):
[ ] 部署 NodeManager
[ ] 配置节点参数
[ ] 设置为 LCV 税收接收者

验证 (3h):
[ ] 购买测试节点
[ ] 模拟税收分配
[ ] 测试 claim 功能
[ ] 测试法币购买流程

验收 (1h):
[ ] 检查所有功能
[ ] 确认测试通过
[ ] 更新文档
```

### ✅ Milestone 3 验收标准
- [ ] AccountManager 所有测试通过
- [ ] NodeManager 所有测试通过
- [ ] 测试覆盖率 >75%
- [ ] 部署到测试网成功
- [ ] 能注册账号并创建钱包
- [ ] 能购买节点（链上+法币）
- [ ] 税收分配计算正确
- [ ] 账号迁移功能正常

---

## ⏳ Milestone 4: Bond 债券系统

### 🎯 目标
实现债券下单、复投和释放机制

### 📦 合约清单
1. BondCore.sol（核心逻辑）
2. BondPackages.sol（套餐管理）
3. BondRelease.sol（释放计算）

### 📅 预计时间：3 周

---

### Week 1: BondPackages & BondCore

#### Day 1-2: 开发 BondPackages.sol
```
功能清单:
[ ] 套餐配置
    - 10天套餐（0.6%日利率，不增长）
    - 30天套餐（1.2%起，增至1.4%）
    - 60天套餐（1.4%起，增至1.6%）
    
[ ] 利率增长
    - 从首次入金开始计时
    - 每60天增长一次
    - 最多增长2次
    
[ ] 套餐查询
    - getPackage(packageId)
    - getCurrentRate(packageId)
    - getNextRateIncrease()
```

**测试（Day 2下午）**:
```
[ ] test/bond/BondPackages.t.sol
    [ ] 测试套餐配置
    [ ] 测试利率增长
    [ ] 测试时间计算
    [ ] 测试管理员设置
```

#### Day 3-4: 开发 BondCore.sol
```
功能清单:
[ ] 订单创建
    - createBond(packageId, amountU, useInternal)
    - 限制检查（5单、300-1000U、冷却）
    - 支付方式（EPH 或 内部USDT）
    - 分配资金（90% InteractionContract，10% Treasury）
    
[ ] 订单管理
    - getBond(bondId)
    - getUserBonds(user)
    - getActiveBonds(user)
    
[ ] 复投
    - reinvest(bondId, useInternal)
    - skipReinvest(bondId)
    - 触发动态奖励
    
[ ] 限制管理
    - setMaxActiveBonds(uint256)
    - setMinBondAmount(uint256)
    - setMaxBondAmount(uint256)
    - setBondCooldown(uint256)
```

**测试（Day 4下午 + Day 5上午）**:
```
[ ] test/bond/BondCore.t.sol
    [ ] 测试订单创建
    [ ] 测试支付方式（EPH/内部USDT）
    [ ] 测试资金分配（90%/10%）
    [ ] 测试订单限制
    [ ] 测试冷却时间
    [ ] 测试复投逻辑
    [ ] 测试边界条件
```

---

### Week 2: BondRelease

#### Day 5-7: 开发 BondRelease.sol
```
功能清单:
[ ] 10天套餐释放
    - 本金：总额 / 10 每天
    - 利息：总额 * 0.6% 每天
    - 全部可提
    
[ ] 30/60天套餐释放
    - 多阶段本金计算
    - 多阶段利息计算
    - 复投逻辑
    - 延迟惩罚
    
[ ] 提取功能
    - claimPrincipal(bondId)
    - claimInterest(bondId)
    - claimAll(bondId)
    
[ ] 查询函数
    - getReleasable(bondId)
    - getTotalReleased(bondId)
    - getClaimable(bondId)
```

**重点测试场景**:
```
[ ] test/bond/BondRelease.t.sol
    
基础场景:
[ ] 10天套餐完整周期
[ ] 30天套餐准时复投
[ ] 60天套餐准时复投

复杂场景:
[ ] 30天套餐延迟复投（惩罚计算）
[ ] 30天套餐跳过复投（只释放本金）
[ ] 60天套餐部分复投
[ ] 提前退出场景

数学验证:
[ ] 验证本金释放公式
[ ] 验证利息释放公式
[ ] 验证复投本金累加
[ ] 验证加权平均成本

边界条件:
[ ] 第1天、第10天、第30天
[ ] 复投临界点
[ ] 最大/最小金额
```

#### Day 8: 集成测试
```
[ ] 完整债券流程测试
    [ ] 用户注册
    [ ] 购买节点
    [ ] 创建债券
    [ ] 等待释放（时间模拟）
    [ ] 复投测试
    [ ] 提取测试
    [ ] 验证资金流
```

---

### Week 3: 部署 & 验收

#### Day 9: 部署
```
[ ] 部署 BondPackages
[ ] 部署 BondRelease
[ ] 部署 BondCore
[ ] 配置依赖关系
[ ] 设置初始参数
```

#### Day 10: 测试网验证
```
[ ] 创建测试订单（10天）
[ ] 创建测试订单（30天）
[ ] 模拟时间推进（Foundry cheatcode）
[ ] 测试复投流程
[ ] 测试提取功能
[ ] 验证资金分配
```

#### Day 11: 文档 & 验收
```
[ ] 编写用户手册
[ ] 更新技术文档
[ ] 记录测试案例
[ ] 准备演示
```

### ✅ Milestone 4 验收标准
- [ ] 所有单元测试通过
- [ ] 测试覆盖率 >80%
- [ ] 复杂数学公式验证正确
- [ ] 部署到测试网成功
- [ ] 能创建各种套餐订单
- [ ] 释放计算准确
- [ ] 复投逻辑正确
- [ ] 延迟惩罚计算正确

---

## ⏳ Milestone 5: Reward 奖励系统

### 🎯 目标
实现动态奖励分配

### 📦 合约清单
1. RewardDistributor.sol（总协调器）
2. NodeReward.sol（节点8%）
3. ReferralReward.sol（推荐15%）
4. PerformanceReward.sol（业绩50%，Merkle Proof）
5. LPReward.sol（LP 15%）
6. DynamicTax.sol（动态税7%）
7. BombPool.sol（爆破池5%，用户触发）

### 📅 预计时间：3 周

---

### Week 1: 基础奖励模块

#### Day 1-2: NodeReward & ReferralReward
```
开发 (Day 1):
[ ] NodeReward.sol
    - 接收8%奖励
    - 加权分配（大节点3%，小节点5%）
    - 延迟发放
    
[ ] ReferralReward.sol
    - 接收15%奖励
    - 直推5%
    - 间推10%
    - 自动发放

测试 (Day 2):
[ ] test/reward/NodeReward.t.sol
[ ] test/reward/ReferralReward.t.sol
```

#### Day 3-4: LPReward & DynamicTax
```
开发 (Day 3):
[ ] LPReward.sol
    - 接收15%奖励
    - 发放给 LCV-EPH LP 持有者
    - 按份额分配
    
[ ] DynamicTax.sol
    - 接收7%奖励
    - 发送到项目方地址
    - 记录累积

测试 (Day 4):
[ ] test/reward/LPReward.t.sol
[ ] test/reward/DynamicTax.t.sol
```

#### Day 5: 部署 & 验证
```
[ ] 部署基础奖励模块
[ ] 测试分配逻辑
[ ] 验证比例计算
```

---

### Week 2: 复杂奖励模块

#### Day 6-8: PerformanceReward（最复杂）
```
开发 (Day 6-7):
[ ] PerformanceReward.sol
    - 接收50%奖励
    - V0-V6 等级系统
    - 小区业绩计算（Merkle Proof）
    - 复杂公式实现
    
[ ] 离线计算脚本（Python/Node.js）
    - 计算小区业绩
    - 生成 Merkle Tree
    - 输出 Merkle Root 和 Proof

测试 (Day 8):
[ ] test/reward/PerformanceReward.t.sol
    - 测试等级系统
    - 测试 Merkle 验证
    - 测试分配计算
    - 模拟复杂场景
```

#### Day 9-11: BombPool（最复杂）
```
开发 (Day 9-10):
[ ] BombPool.sol
    - 接收5%奖励
    - 80%当日分配，20%留存
    - 14:00爆破（40%，最后10单）
    - 18:00爆破（40%，最后10单）
    - 时间奖励（20%，06:00-24:00）
    - 累积1000U触发
    - 用户触发机制
    
[ ] Ring Buffer 实现
[ ] 时间计算逻辑
[ ] 加权分配算法

测试 (Day 11):
[ ] test/reward/BombPool.t.sol
    - 测试奖池累积
    - 测试14:00触发
    - 测试18:00触发
    - 测试时间奖励
    - 测试用户触发
    - 测试加权分配
    - 模拟时间推进
```

---

### Week 3: RewardDistributor & 集成

#### Day 12-13: RewardDistributor
```
开发 (Day 12):
[ ] RewardDistributor.sol
    - 接收复投触发的50%利息
    - 按比例分配到6个模块
    - 第二天0点后触发 InteractionContract.buyLCV()
    - 分发 LCV 到各模块
    
测试 (Day 12下午):
[ ] test/reward/RewardDistributor.t.sol

集成测试 (Day 13):
[ ] 测试完整奖励流
    - 用户复投
    - 触发奖励
    - 分配到各模块
    - 用户 claim
```

#### Day 14-15: 部署 & 验收
```
部署 (Day 14):
[ ] 部署所有奖励模块
[ ] 配置依赖关系
[ ] 设置初始参数

验证 (Day 15):
[ ] 完整奖励流测试
[ ] 验证分配比例
[ ] 验证计算准确性
[ ] 压力测试
```

### ✅ Milestone 5 验收标准
- [ ] 所有单元测试通过
- [ ] 测试覆盖率 >75%
- [ ] 分配比例准确（8%+15%+50%+15%+7%+5%=100%）
- [ ] Merkle Proof 验证正常
- [ ] 爆破池逻辑正确
- [ ] 用户触发机制正常
- [ ] 部署到测试网成功

---

## ⏳ Milestone 6: Interaction 层 & 完整集成

### 🎯 目标
完成资金流转和控价机制，整合所有模块

### 📦 合约清单
1. InteractionContract.sol（全局资金池）
2. LiquidityManager.sol（LP管理）

### 📅 预计时间：2 周

---

### Week 1: 核心合约

#### Day 1-3: InteractionContract
```
开发 (Day 1-2):
[ ] InteractionContract.sol
    - 接收用户入金（90%/10%分配）
    - EPH 资金池管理
    - LCV 预存池管理
    - 每日买 LCV（控价机制）
    - 用户提现（本金+利息）
    - 充值功能
    
[ ] 控价算法
    - 涨幅 ≤5%：直接购买
    - 涨幅 >5%：只买到5%，多余EPH打国库，不足LCV从预存池补
    - AMM 曲线模拟（二分查找）

测试 (Day 3):
[ ] test/interaction/InteractionContract.t.sol
    - 测试资金分配
    - 测试控价机制（各种涨幅）
    - 测试AMM计算
    - 测试提现逻辑
    - 测试余额管理
```

#### Day 4-5: LiquidityManager
```
开发 (Day 4上午):
[ ] LiquidityManager.sol
    - 存入 LP Token
    - 取出 LP Token
    - 应急撤 LP
    - LP 部分分配（LCV发奖，EPH打国库）

测试 (Day 4下午):
[ ] test/interaction/LiquidityManager.t.sol

集成测试 (Day 5):
[ ] 与 InteractionContract 集成
[ ] 测试应急撤LP流程
[ ] 验证资金分配
```

---

### Week 2: 完整集成 & 验收

#### Day 6-8: 端到端集成测试
```
测试场景:
[ ] test/integration/FullFlow.t.sol

完整用户流程:
[ ] 用户注册
    - 创建账号
    - 自动创建 UserWallet
    - 验证推荐关系
    
[ ] 购买节点
    - 链上购买（支付EPH）
    - 验证份数记录
    
[ ] 债券下单
    - 支付EPH（90%/10%分配）
    - 创建订单
    - 验证资金流
    
[ ] 债券释放
    - 时间推进
    - 本金释放
    - 利息释放
    
[ ] 复投
    - 触发复投
    - 触发动态奖励
    - 验证50%利息分配
    
[ ] 动态奖励
    - 第二天触发
    - buyLCV（控价）
    - 分发到各模块
    - 用户 claim
    
[ ] LCV 提现
    - 提取 DAPP 来源 LCV
    - 计算盈利税
    - 验证扣税正确
    
[ ] 爆破池
    - 用户下单
    - 14:00触发
    - 18:00触发
    - 时间奖励

压力测试:
[ ] 100 用户并发
[ ] 大额订单测试
[ ] 极端价格波动
[ ] 资金池耗尽场景
```

#### Day 9: 部署到测试网
```
[ ] 按顺序部署所有合约
[ ] 配置所有依赖关系
[ ] 设置初始参数
[ ] 充值初始资金
    - 2500万 EPH 到 InteractionContract
    - 100万 LCV 到 InteractionContract
[ ] 创建测试数据
```

#### Day 10: 手动测试
```
[ ] 模拟真实用户操作
[ ] 验证所有功能
[ ] 测试边界条件
[ ] 记录测试结果
```

#### Day 11-12: Bug 修复 & 优化
```
[ ] 修复发现的问题
[ ] Gas 优化
[ ] 代码审查
[ ] 更新文档
```

#### Day 13-14: 最终验收
```
[ ] 所有测试通过
[ ] 测试覆盖率 >80%
[ ] 功能完整性检查
[ ] 文档完整性检查
[ ] 准备审计材料
```

### ✅ Milestone 6 验收标准
- [ ] 所有合约测试通过
- [ ] 端到端测试通过
- [ ] 测试覆盖率 >80%
- [ ] 控价机制验证正确
- [ ] 完整资金流测试通过
- [ ] 部署到测试网成功
- [ ] 所有功能手动验证通过
- [ ] 文档齐全
- [ ] 代码审查完成

---

## 📊 测试策略详解

### 测试类型

#### 1. 单元测试（每个合约必须）
```solidity
// 示例结构
contract MyContractTest is Test {
    MyContract public myContract;
    
    function setUp() public {
        // 部署和初始化
    }
    
    function testBasicFunction() public {
        // 测试基本功能
    }
    
    function testFailUnauthorized() public {
        // 测试失败场景
    }
    
    function testFuzz_Amount(uint256 amount) public {
        // 模糊测试
    }
}
```

#### 2. 集成测试
```solidity
// 测试多个合约交互
contract IntegrationTest is Test {
    // 部署多个合约
    // 测试完整流程
}
```

#### 3. Fork 测试（使用真实网络状态）
```bash
forge test --fork-url $BSC_TESTNET_RPC
```

### 测试覆盖率目标
- **最低要求**: 70%
- **推荐**: 80%
- **理想**: >90%

### 运行测试
```bash
# 运行所有测试
forge test

# 运行特定测试
forge test --match-contract UserWalletTest

# 查看覆盖率
forge coverage

# 生成覆盖率报告
forge coverage --report lcov
```

---

## 🚀 部署策略

### 部署顺序（严格按此顺序）

```
Phase 1: 基础层
  1. EPHToken
  2. LCVToken
  3. Treasury
  
Phase 2: 价格 & 流动性
  4. 创建 EPH-USDT v3 池（手动）
  5. 创建 LCV-EPH v2 池（手动）
  6. PriceOracle
  
Phase 3: UserWallet 层
  7. UserWallet（实现）
  8. UserWalletFactory
  
Phase 4: 账号 & 节点
  9. AccountManager
  10. NodeManager
  
Phase 5: 债券系统
  11. BondPackages
  12. BondRelease
  13. BondCore
  
Phase 6: 奖励系统
  14. NodeReward
  15. ReferralReward
  16. PerformanceReward
  17. LPReward
  18. DynamicTax
  19. BombPool
  20. RewardDistributor
  
Phase 7: 交互层
  21. LiquidityManager
  22. InteractionContract
  
Phase 8: 配置
  - 设置所有依赖关系
  - 配置授权和权限
  - 充值初始资金
```

### 部署脚本模板
```solidity
contract DeployMilestoneX is Script {
    function run() external {
        vm.startBroadcast(deployerPrivateKey);
        
        // 1. 部署合约
        // 2. 初始化配置
        // 3. 设置依赖
        // 4. 验证部署
        
        vm.stopBroadcast();
        
        // 5. 保存地址
    }
}
```

---

## 📝 文档要求

### 每个 Milestone 必须包含
1. **代码注释**
   - 每个函数的 NatSpec 注释
   - 复杂逻辑的行内注释
   
2. **测试文档**
   - 测试场景说明
   - 测试数据说明
   
3. **部署文档**
   - 部署步骤
   - 配置参数
   - 测试网地址
   
4. **用户手册**
   - 功能说明
   - 使用示例
   - 常见问题

---

## ⏰ 时间估算总览

| Milestone | 开发时间 | 测试时间 | 部署时间 | 总计 |
|-----------|---------|---------|---------|------|
| M1（已完成） | 1周 | 0周 | 1天 | **1周** |
| M2（核心完成） | 0周 | 2天 | 0.5天 | **0.5周** |
| M3 | 1.5周 | 0.5周 | 1天 | **2周** |
| M4 | 2周 | 0.5周 | 2天 | **3周** |
| M5 | 2周 | 0.5周 | 2天 | **3周** |
| M6 | 1周 | 1周 | 2天 | **2.5周** |
| **总计** | | | | **12-13周** |

---

## ✅ 质量保证清单

### 开发阶段
- [ ] 代码遵循 Solidity Style Guide
- [ ] 所有函数有 NatSpec 注释
- [ ] 复杂逻辑有详细注释
- [ ] 使用 OpenZeppelin 标准库
- [ ] 避免已知漏洞模式

### 测试阶段
- [ ] 单元测试覆盖率 >70%
- [ ] 所有测试通过
- [ ] 测试边界条件
- [ ] 测试失败场景
- [ ] 进行模糊测试

### 部署阶段
- [ ] 在测试网部署成功
- [ ] 手动验证所有功能
- [ ] 记录所有合约地址
- [ ] 更新配置文件
- [ ] 验证合约代码（BSCScan）

### 验收阶段
- [ ] 所有验收标准达成
- [ ] 文档完整
- [ ] 无已知严重 bug
- [ ] 团队 code review 通过
- [ ] 准备审计材料

---

## 🎯 当前行动计划

### 立即开始：Milestone 2 测试（1-2天）

#### 今天（Day 1）
```
上午 (3-4h):
[ ] 创建测试文件结构
[ ] 编写 UserWallet 基础测试
    - testInitialize
    - testDepositEPH
    - testWithdrawEPH
    - testDepositLCV_DAPPSource
    - testDepositLCV_OtherSource

下午 (3-4h):
[ ] 继续 UserWallet 测试
    - testWithdrawLCV_ProfitTax
    - testAddAuthorizedContract
    - testRemoveAuthorizedContract
    - testInternalUSDT
    - testEmergencyWithdraw
    
[ ] 运行测试并修复问题
```

#### 明天（Day 2）
```
上午 (2-3h):
[ ] 编写 UserWalletFactory 测试
    - testCreateWallet
    - testBatchCreateWallets
    - testGetWallet
    - testUpdateImplementation

下午 (2-3h):
[ ] 部署到测试网
    - 编写部署脚本
    - 执行部署
    - 验证功能

[ ] 文档更新
    - 更新 README
    - 记录测试网地址
```

---

**准备好开始 Milestone 2 的测试了吗？** 🚀

