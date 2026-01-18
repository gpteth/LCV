# 合约升级：移除 Try/Catch 语句

## 概述

本次升级移除了所有合约中的 `try/catch` 语句，改为直接的错误处理机制。这将提高错误的可见性和调试能力，使合约行为更加可预测。

## 升级的合约

### 核心合约
1. **BondCore** - 债券核心合约
2. **InteractionContract** - 交互合约
3. **RewardDistributor** - 奖励分发器

### 奖励模块
4. **ReferralReward** - 推荐奖励
5. **PerformanceReward** - 业绩奖励
6. **NodeReward** - 节点奖励
7. **SmallAreaReward** - 小区奖励
8. **BombPool** - 炸弹池

### 代币合约
9. **LCVToken** - LCV 代币合约

## 主要变更

### 1. BondCore.sol
- 移除了 `packages.startLaunchIfNeeded()` 的 try/catch
- 移除了 `accountManager.updateLevelOnOrder()` 的 try/catch
- 移除了 `accountManager.updateLevelOnExpiry()` 的 try/catch
- 移除了 `IBombPoolOrderRecorder.recordOrder()` 的 try/catch
- 简化了 `_triggerAutoRun()` 函数

### 2. InteractionContract.sol
- 移除了奖励系统所有模块调用的 try/catch
- 移除了 `triggerDailyRedemption()` 的 try/catch
- 移除了 `finalizeDay()` 的 try/catch
- 移除了各奖励模块 `computeDay()` 和 `releaseDay()` 的 try/catch
- 简化了 `executeSellForWallet()` 中的 autoRun 调用

### 3. RewardDistributor.sol
- 移除了委托模块通知的 try/catch
- 改为直接调用，失败时会 revert

### 4. 奖励模块合约
- 移除了批量释放操作中的 try/catch
- 单个钱包释放失败会导致整个批次失败

### 5. LCVToken.sol
- 移除了价格获取的 try/catch
- 移除了 UserWallet 记录的 try/catch
- 移除了 InteractionContract 记录的 try/catch
- 移除了 NodeManager 分配的 try/catch

## 升级步骤

### 方案一：分步升级（推荐）

#### 第一步：升级核心合约
```bash
forge script script/upgrade/UpgradeStep1_CoreContracts.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

升级合约：
- BondCore ✅
- InteractionContract ✅
- RewardDistributor ✅

#### 第二步：升级奖励模块（修复版）
```bash
forge script script/upgrade/UpgradeStep2_RewardModules_Fixed.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

升级合约：
- ReferralReward ✅
- PerformanceReward ✅
- NodeReward ✅
- SmallAreaReward ✅
- ~~BombPool~~ (需要其 owner 单独升级)

#### 第三步：由其他 owner 升级的合约

**BombPool 升级**（由 owner `0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E` 执行）：
```bash
forge script script/upgrade/UpgradeBombPoolOnly.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

**LCVToken 升级**（由 owner `0x64FCd6501812Eea4f161079Eb3F3De0C56C85E5E` 执行）：
```bash
forge script script/upgrade/UpgradeLCVTokenOnly.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

### 方案二：一次性升级
```bash
forge script script/upgrade/UpgradeAllContractsRemoveTryCatch.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

## 测试验证

### 升级后测试
```bash
forge script script/upgrade/TestUpgradedContracts.s.sol --rpc-url https://bsc-testnet-rpc.publicnode.com --broadcast -vvv
```

### 手动测试清单

#### 1. 核心功能测试
- [ ] 创建债券
- [ ] 复投操作
- [ ] 领取本金和利息
- [ ] 奖励系统自动触发

#### 2. 奖励系统测试
- [ ] 每日兑付 (triggerDailyRedemption)
- [ ] 奖励分配 (finalizeDay)
- [ ] 各模块奖励计算
- [ ] 奖励释放到用户钱包

#### 3. 错误处理测试
- [ ] 验证失败时合约正确 revert
- [ ] 错误信息清晰可见
- [ ] 不再有静默失败

#### 4. LCV 代币测试
- [ ] 转账功能
- [ ] 税收计算
- [ ] 价格获取
- [ ] 来源记录

## 风险评估

### 高风险变更
1. **奖励系统调用** - 任何模块失败都会导致整个奖励流程失败
2. **价格获取** - Oracle 失败会直接导致交易失败
3. **外部合约依赖** - AccountManager、NodeManager 等失败会影响主流程

### 缓解措施
1. **充分测试** - 在测试网进行全面测试
2. **分步升级** - 降低一次性升级的风险
3. **监控机制** - 升级后密切监控合约状态
4. **回滚准备** - 保留旧版本实现合约地址

## 预期影响

### 正面影响
1. **错误可见性** - 失败原因更加明确
2. **调试便利** - 更容易定位问题
3. **行为可预测** - 不会有部分成功的情况
4. **代码简洁** - 移除异常处理逻辑

### 潜在风险
1. **失败传播** - 单点失败可能影响整个流程
2. **用户体验** - 某些操作可能更容易失败
3. **依赖稳定性** - 对外部合约稳定性要求更高

## 升级后监控

### 关键指标
1. **交易成功率** - 监控各类交易的成功率
2. **错误频率** - 统计常见错误类型
3. **奖励分配** - 确保奖励系统正常运行
4. **用户反馈** - 收集用户使用体验

### 应急预案
1. **快速回滚** - 如发现严重问题，立即回滚到旧版本
2. **热修复** - 针对特定问题部署修复版本
3. **暂停功能** - 必要时暂停受影响的功能模块

## 总结

本次升级通过移除 try/catch 语句，提高了合约的错误处理能力和调试便利性。虽然可能增加某些操作的失败概率，但换来了更好的错误可见性和系统可靠性。

建议采用分步升级方案，并在每个步骤后进行充分测试，确保系统稳定运行。