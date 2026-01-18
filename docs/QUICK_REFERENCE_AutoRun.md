# 自动触发奖励结算 - 快速参考

## 🎯 一句话总结

**用户的任何交易（下单、复投、领取、卖出）都会自动触发昨天的奖励结算，无需手动操作！**

## ✅ 触发点清单

| 交易 | 函数 | 触发方式 | 状态 |
|-----|------|---------|------|
| 下单 | `createBond()` | `_triggerAutoRun()` | ✅ |
| 复投 | `reinvest()` | `_triggerAutoRun()` | ✅ |
| 领取本金 | `claimPrincipal()` | `_triggerAutoRun()` | ✅ |
| 领取利息 | `claimInterest()` | `_triggerAutoRun()` | ✅ |
| 一键领取 | `claimAll*()` | `_triggerAutoRun()` | ✅ |
| 卖出 | `executeSellForWallet()` | `autoRun(3)` | ✅ |

## 🔧 核心机制

```solidity
// 每次用户交易都会调用
function _triggerAutoRun() public {
    // 处理昨天（day-1）的结算
    // Gas 限制：5M
    // 失败不影响主交易
    try IC.autoRunForDay{gas: 5000000}(dayNow - 1, 30) {} catch {}
}
```

## 📊 结算流程

```
用户交易
  ↓
触发结算（T+1）
  ↓
1. 买 LCV（用 EPH）
2. 拆分奖励（LP/税/各模块）
3. 计算奖励（RR/PR/NR）
4. 炸弹池结算
5. 释放到钱包
  ↓
用户收到 LCV
```

## ⚙️ 配置参数

```solidity
// InteractionContract
autoRRMaxUsers = 20;      // 推荐奖励：每次最多处理 20 人
autoPRMaxUsers = 20;      // 业绩奖励：每次最多处理 20 人
autoNRMaxHolders = 20;    // 节点奖励：每次最多处理 20 人
autoReleaseLimit = 50;    // 释放奖励：每次最多处理 50 个钱包
autoBackDays = 7;         // 回溯天数：处理最近 7 天

// BondCore._triggerAutoRun()
gas: 5000000              // 给结算分配 5M gas
maxOps: 30                // 单次最多 30 个操作
```

## 💰 Gas 消耗

- **主交易**：200k - 500k
- **结算**：最多 5M（有限制）
- **总计**：约 5.2M - 5.5M

## 🛡️ 安全保护

✅ **双层 try/catch**：结算失败不影响主交易  
✅ **Gas 限制**：最多 5M，防止耗尽  
✅ **操作限制**：maxOps=30，防止无限循环  
✅ **T+1 规则**：只处理昨天，避免重复  

## 🔄 备用方案

如果用户交易不足：

1. **Keeper 脚本**：`keeper/auto_release_day.sh`
2. **手动触发**：`IC.autoRunForDay(day, 30)`
3. **前端按钮**：提供"手动结算"功能

## 📱 前端集成

```typescript
// 1. 估算 gas（包含结算）
const mainGas = await bondCore.estimateGas.createBond(packageId, amountU);
const totalGas = mainGas + 5_000_000n;  // 加上结算 gas

// 2. 执行交易（会自动触发结算）
const tx = await bondCore.createBond(packageId, amountU, {
  gasLimit: totalGas * 120n / 100n  // 留 20% 余量
});

// 3. 等待确认
await tx.wait();
console.log('下单成功，昨天的奖励已自动结算');
```

## 🧪 测试命令

```bash
# 验证触发点配置
forge script script/test/VerifyAutoRunTriggers.s.sol --rpc-url $RPC_URL -vvv

# 测试自动触发
forge script script/test/TestAutoRunTrigger.s.sol --rpc-url $RPC_URL -vvv

# 手动触发结算
forge script script/MonitorAutoRun.s.sol --rpc-url $RPC_URL --broadcast
```

## 📚 详细文档

- [TRANSACTION_TRIGGER_STATUS.md](./TRANSACTION_TRIGGER_STATUS.md) - 完整状态报告
- [TRANSACTION_TRIGGER_REWARDS.md](./TRANSACTION_TRIGGER_REWARDS.md) - 实现说明
- [AUTO_RUN_USAGE_GUIDE.md](./AUTO_RUN_USAGE_GUIDE.md) - 使用指南
- [Frontend_AutoRun_Integration.md](./guides/Frontend_AutoRun_Integration.md) - 前端集成

## ❓ 常见问题

**Q: 结算失败会影响我的交易吗？**  
A: 不会！结算使用 try/catch 保护，失败不影响主交易。

**Q: 为什么要等到 T+1 才结算？**  
A: 因为需要等当天所有复投数据收集完毕，才能计算奖励。

**Q: 如果某天没人交易怎么办？**  
A: 可以使用 Keeper 脚本或前端手动触发结算。

**Q: Gas 会不会很贵？**  
A: 结算 gas 最多 5M，约 0.01-0.02 BNB（取决于 gas price）。

**Q: 可以关闭自动触发吗？**  
A: 不建议关闭，这是系统的核心机制。如果担心 gas，可以调整配置参数。

## 🎉 总结

✅ **已实现**：完整的自动触发机制  
✅ **已保护**：失败不影响主交易  
✅ **已优化**：Gas 和操作数限制  
✅ **已完善**：所有主要交易都已启用  

**你的系统已经准备好了，用户只需正常交易，奖励会自动结算！** 🚀
