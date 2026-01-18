# 临时禁用 AutoRun 修改说明

## 修改日期
2026-01-17

## 修改目的
为了测试动态奖励流程，临时禁用 BondCore 中的自动结算触发机制，避免在创建债券时因为没有再投资数据而导致交易失败。

## 修改内容

### 1. BondCore.sol - 注释掉所有 `_triggerAutoRun()` 调用

已在以下函数中临时禁用 autoRun：

| 函数名 | 行号 | 状态 |
|--------|------|------|
| `createBond()` | 542 | ✅ 已禁用 |
| `claimPrincipal()` | 1228 | ✅ 已禁用 |
| `claimInterest()` | 1248 | ✅ 已禁用 |
| `claimAllPrincipal()` | 1281 | ✅ 已禁用 |
| `claimAllInterest()` | 1311 | ✅ 已禁用 |
| `reserveAllInterestToInternal()` | 1342 | ✅ 已禁用 |
| `claimAll()` | 1382 | ✅ 已禁用 |
| `reinvest()` | 1639 | ✅ 已禁用 |
| `batchReinvest()` | 1688 | ✅ 已禁用（原本就注释） |
| `skipReinvest()` | 1771 | ✅ 已禁用 |

**修改方式：**
```solidity
// 原代码：
_triggerAutoRun();

// 修改后：
// _triggerAutoRun();  // 临时禁用
```

### 2. InteractionContract.sol - triggerDailyRedemption 已修复

`triggerDailyRedemption()` 函数已经包含零再投资处理逻辑（第 597-601 行）：

```solidity
// ✅ 如果没有再投资，直接标记为已兑付并返回
if (amountU == 0) {
    redeemed[day] = true;
    emit DailyRedemptionExecuted(day, 0, 0, 0, 0, 0, 0, 0);
    return;
}
```

**无需额外修改。**

### 3. 创建测试脚本

新增 `script/test/CreateTestBondSimple.s.sol`：
- 简化的债券创建脚本
- 不依赖 autoRun 机制
- 适用于测试环境

## 使用方法

### 创建测试债券

```bash
# 1. 确保环境变量已设置
source .env

# 2. 运行测试脚本
forge script script/test/CreateTestBondSimple.s.sol:CreateTestBondSimple \
    --rpc-url $RPC_URL \
    --broadcast \
    -vvv
```

### 手动触发结算（如需要）

如果需要手动触发某天的结算，可以直接调用：

```solidity
// 通过 InteractionContract
interactionContract.autoRunForDay(day, maxOps);

// 或通过 BondCore（如果重新启用）
bondCore._triggerAutoRun();
```

## 恢复步骤

当测试完成后，需要恢复 autoRun 机制：

1. **取消注释所有 `_triggerAutoRun()` 调用**
   ```bash
   # 在 src/bond/BondCore.sol 中搜索：
   // _triggerAutoRun();
   
   # 恢复为：
   _triggerAutoRun();
   ```

2. **重新部署或升级合约**
   ```bash
   # 如果是可升级合约，运行升级脚本
   forge script script/upgrade/UpgradeBondCoreOnly.s.sol --broadcast
   ```

3. **验证恢复**
   ```bash
   # 运行验证脚本
   forge script script/test/VerifyAutoRunTriggers.s.sol
   ```

## 注意事项

⚠️ **重要提醒：**

1. **仅用于测试环境**
   - 此修改仅适用于测试网/本地环境
   - 主网部署前必须恢复 autoRun 机制

2. **手动结算**
   - 禁用 autoRun 后，需要手动触发每日结算
   - 可以使用 `InteractionContract.autoRunForDay()` 或 `autoRun()`

3. **影响范围**
   - 用户交易不会自动触发奖励结算
   - 动态奖励需要手动触发或等待其他触发源

4. **测试完成后**
   - 必须恢复所有 `_triggerAutoRun()` 调用
   - 重新部署/升级合约
   - 验证 autoRun 机制正常工作

## 相关文档

- [动态奖励测试指南](./DYNAMIC_REWARD_TEST_GUIDE.md)
- [AutoRun 快速参考](./docs/QUICK_REFERENCE_AutoRun.md)
- [交易触发状态](./docs/TRANSACTION_TRIGGER_STATUS.md)

## 修改记录

| 日期 | 修改人 | 说明 |
|------|--------|------|
| 2026-01-17 | Kiro | 临时禁用 BondCore 中所有 autoRun 调用 |
| 2026-01-17 | Kiro | 创建简化测试脚本 CreateTestBondSimple.s.sol |
