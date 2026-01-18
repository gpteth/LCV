# InteractionContract 升级总结

## 升级时间
2026-01-17

## 升级内容

### 主要优化
1. **优化 autoRunForDay gas 消耗**
   - 移除历史天数循环处理逻辑，避免 gas 耗尽
   - 只处理当天的 release，不再循环处理历史天数
   
2. **新增 releaseForDay 函数**
   - 用于单独释放某天的奖励（补发历史天数）
   - 可以多次调用，每次推进一批 offset
   - 支持 ReferralReward、PerformanceReward、NodeReward、BombPool 的奖励释放

3. **新增 autoRun 函数**
   - 默认处理最近 autoBackDays 天的懒结算（permissionless）
   - 从最旧的天开始处理，确保按顺序计算
   - 每天分配一定的 ops，避免 gas 耗尽

4. **新增内部函数 _autoRunForDayInternal**
   - 处理单天的懒结算（不触发事件，内部使用）
   - 用于 autoRun 函数的批量处理

## 合约地址

### BSC 测试网 (Chain ID: 97)
- **代理地址**: `0x0Bc9765c243b2693DF0FE7b9803660af3E90472a`
- **新实现地址**: `0x8d6Bb368e3C83aDBE17Db0f01c9547e61e6324A9`
- **旧实现地址**: (未记录)

## 升级交易

### 部署新实现
- **交易哈希**: `0x460420c0f4348453ca308af6e65d4d9f689d2eed906274afe72c8d6de6d40155`
- **区块高度**: 84941904
- **Gas 消耗**: 4,252,545 gas (0.004252545 BNB)

### 升级代理
- **交易哈希**: `0xc344c2371736f3e49ce0e60ed5feeb84c9bdebc707fe5cb7d3b15850512b7b61`
- **区块高度**: 84941904
- **Gas 消耗**: 37,609 gas (0.000037609 BNB)

### 总计
- **总 Gas 消耗**: 4,290,154 gas (0.004290154 BNB)

## 验证状态
✅ 合约已在 BSCScan 上验证
- **验证地址**: https://testnet.bscscan.com/address/0x8d6bb368e3c83adbe17db0f01c9547e61e6324a9

## 升级原因
之前的 autoRunForDay 函数在处理历史天数时会循环处理多天的 release，导致 gas 消耗过高，可能超出区块 gas 限制。本次升级通过以下方式解决：

1. autoRunForDay 只处理当天的 release
2. 新增 releaseForDay 函数用于单独补发历史天数
3. 新增 autoRun 函数用于批量处理最近多天（可配置）

## 使用建议

### 日常触发
```solidity
// 触发昨天的懒结算（推荐）
interactionContract.autoRunForDay(currentDay - 1, 20);
```

### 批量处理最近多天
```solidity
// 处理最近 7 天（默认 autoBackDays=7）
interactionContract.autoRun(100);
```

### 补发历史天数
```solidity
// 单独释放某天的奖励
interactionContract.releaseForDay(day);
```

## 配置参数
- `autoRRMaxUsers`: 20 (ReferralReward 每次处理的最大用户数)
- `autoPRMaxUsers`: 20 (PerformanceReward 每次处理的最大用户数)
- `autoNRMaxHolders`: 20 (NodeReward 每次处理的最大持有者数)
- `autoReleaseLimit`: 50 (每次 release 的最大数量)
- `autoBackDays`: 7 (autoRun 默认处理的天数)

可通过 `setAutoConfig` 函数调整这些参数。

## 注意事项
1. autoRunForDay 和 autoRun 都是 permissionless 的，任何人都可以调用
2. releaseForDay 也是 permissionless 的，可以多次调用推进 offset
3. 建议前端/keeper 定期调用 autoRun 或 autoRunForDay 触发懒结算
4. 如果发现某天的奖励未释放，可以手动调用 releaseForDay 补发

## 升级脚本
```bash
forge script script/upgrade/UpgradeInteractionContract.s.sol:UpgradeInteractionContract \
  --rpc-url $BSC_TESTNET_RPC \
  --broadcast \
  -vvv
```
