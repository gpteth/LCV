# 动态奖励 Gas 优化分析

## 当前 Gas 消耗（测试数据）

| 函数 | Gas 消耗 | 说明 |
|------|----------|------|
| `SmallAreaReward.distributePending` | 456k-507k | 最高消耗 |
| `SmallAreaReward.claimAll` | 175k | 一键领取 |
| `SmallAreaReward.release` | 128k | 单次释放 |
| `SmallAreaReward.computeWeights` | 112k | 权重计算 |
| `SmallAreaReward.notifyDay` | 101k | 通知奖励 |
| `ReferralReward.computeDay` | ~100k+ | 推荐奖励计算 |

## 主要 Gas 消耗点分析

### 1. `distributePending` - 最大消耗点

**问题**：每个用户需要：
- 2次外部调用：`controller.smallAreaU()` + `accountManager.getLevelBonusBps()`
- 1次外部调用：`accountManager.getWallet()`
- 多次 storage 写入：`pending`, `_walletSeen`, `_dayWallets`, `_walletDaySeen`, `_walletDays`

**优化方案**：
1. 合并外部调用：创建批量查询接口
2. 减少 storage 写入：使用 bitmap 替代 mapping(bool)
3. 延迟记录：只在有奖励时才记录 wallet

### 2. `computeWeights` - 中等消耗

**问题**：每个用户需要：
- 2次外部调用：`controller.smallAreaU()` + `accountManager.getLevelBonusBps()`
- 1次 storage 写入：累加 `dayTotalWeighted`

**优化方案**：
1. 批量查询：一次调用获取多个用户数据
2. 内存累加：先在内存中累加，最后一次写入 storage

### 3. `release` / `claimAll` - 转账消耗

**问题**：
- ERC20 转账：~50k gas
- `recordDappLCV` 外部调用：~20k gas
- storage 更新：~20k gas

**优化方案**：
1. 批量转账：合并多个小额转账
2. 延迟记账：允许批量 recordDappLCV

## 具体优化实现

### 优化 1：批量查询接口

在 `OnchainRewardsController` 添加：

```solidity
function batchSmallAreaBonusU(address[] calldata users) 
    external view returns (uint256[] memory bonusU) 
{
    bonusU = new uint256[](users.length);
    for (uint256 i = 0; i < users.length; i++) {
        bonusU[i] = smallAreaBonusU(users[i]);
    }
}
```

### 优化 2：使用 bitmap 替代 bool mapping

```solidity
// 原来：mapping(uint256 => mapping(address => bool)) private _walletSeen;
// 优化：使用 bitmap（每 256 个地址共享一个 slot）

mapping(uint256 => mapping(uint256 => uint256)) private _walletSeenBitmap;

function _isWalletSeen(uint256 day, address wallet) internal view returns (bool) {
    uint256 index = uint256(uint160(wallet));
    uint256 bucket = index / 256;
    uint256 bit = index % 256;
    return (_walletSeenBitmap[day][bucket] >> bit) & 1 == 1;
}

function _setWalletSeen(uint256 day, address wallet) internal {
    uint256 index = uint256(uint160(wallet));
    uint256 bucket = index / 256;
    uint256 bit = index % 256;
    _walletSeenBitmap[day][bucket] |= (1 << bit);
}
```

### 优化 3：内存累加后批量写入

```solidity
function distributePending(uint256 day, uint256 maxUsers) external {
    // ... 前置检查 ...
    
    address[] memory users = accountManager.getUsers(cur, end - cur);
    
    // 内存中累加
    address[] memory wallets = new address[](users.length);
    uint256[] memory rewards = new uint256[](users.length);
    uint256 validCount = 0;
    
    for (uint256 i = 0; i < users.length; i++) {
        (address w, uint256 reward) = _rewardForUser(users[i], v);
        if (reward > 0) {
            wallets[validCount] = w;
            rewards[validCount] = reward;
            validCount++;
        }
    }
    
    // 批量写入 storage
    for (uint256 i = 0; i < validCount; i++) {
        pending[day][wallets[i]] += rewards[i];
        _rememberWallet(day, wallets[i]);
    }
}
```

### 优化 4：减少 _rememberWallet 的 storage 操作

```solidity
function _rememberWallet(uint256 day, address wallet) internal {
    if (wallet == address(0)) return;
    
    // 使用 bitmap 检查（节省 ~2000 gas）
    if (_isWalletSeen(day, wallet)) return;
    _setWalletSeen(day, wallet);
    
    _dayWallets[day].push(wallet);
    
    // 延迟记录 _walletDays（可选：移到 claim 时记录）
}
```

## 预期优化效果

| 函数 | 优化前 | 优化后 | 节省 |
|------|--------|--------|------|
| `distributePending` (per user) | ~50k | ~30k | 40% |
| `computeWeights` (per user) | ~5k | ~3k | 40% |
| `_rememberWallet` | ~45k | ~25k | 44% |

## 实施建议

1. **Phase 1**：添加批量查询接口（低风险）
2. **Phase 2**：优化 `_rememberWallet`（中风险）
3. **Phase 3**：重构 `distributePending`（高风险，需要充分测试）

## 测试命令

```bash
# 运行 gas 测试
forge test --match-contract SmallAreaRewardTest --gas-report -vv

# 调试脚本
forge script script/debug/DebugDynamicReward.s.sol --sig "checkSystem()" --rpc-url $RPC_URL
```
