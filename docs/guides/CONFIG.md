# LCV 项目配置文件 ✅

> 所有核心参数已确认，可以开始开发！

## 一、网络配置

```bash
# BSC 测试网
NETWORK=bsc-testnet
RPC_URL=https://data-seed-prebsc-1-s1.binance.org:8545/
CHAIN_ID=97
EXPLORER=https://testnet.bscscan.com

# BSC 主网（后续）
# NETWORK=bsc-mainnet
# RPC_URL=https://bsc-dataseed1.binance.org/
# CHAIN_ID=56
# EXPLORER=https://bscscan.com
```

---

## 二、代币配置

### EPH Token
```solidity
name: "EPH Token"
symbol: "EPH"
decimals: 18
totalSupply: 1_000_000_000e18  // 10亿

// 初始分配（部署时）
recipient: <项目方地址>  // 接收全部供应
```

### LCV Token
```solidity
name: "LCV Token"
symbol: "LCV"
decimals: 18
totalSupply: 21_000_000e18  // 2100万

// 初始分配（部署时）
liquidityPool: 20_000_000e18    // 95.24% → LCV-EPH v2 池
interactionContract: 1_000_000e18  // 4.76% → InteractionContract

// 税收配置
buyTax: 3%   // 买入税
sellTax: 23% // 卖出税
burnRate: 20% // 卖出税中的销毁比例

// 交易开关（默认）
buyEnabled: false   // 默认禁止买入
sellEnabled: true   // 允许卖出
```

---

## 三、核心合约配置

### InteractionContract
```solidity
// 初始充值（部署后立即充值）
initialEPH: 25_000_000e18  // 2500万 EPH
initialLCV: 1_000_000e18   // 100万 LCV（部署时自动分配）

// 资金分配比例
treasuryRatio: 10  // 10% 入金打国库
poolRatio: 90      // 90% 留资金池

// 控价配置
priceIncreaseLimit: 5  // 默认5%，可调整（1-20%）
```

### NodeManager
```solidity
// 大节点配置
bigNode: {
    priceEPH: 1000e18,      // 1000 EPH/份
    maxSupply: 1000,        // 最多1000份
    weight: 10              // 权重10
}

// 小节点配置
smallNode: {
    priceEPH: 100e18,       // 100 EPH/份
    maxSupply: 10000,       // 最多10000份
    weight: 1               // 权重1
}

// 收益方式
autoDistribute: true  // 自动到账（打到 UserWallet）

// 税收分配
bigNodeTaxShare: 3%    // 大节点分3%（从LCV买卖税）
smallNodeTaxShare: 3%  // 小节点分3%（从LCV买卖税）
```

### BondCore
```solidity
// 订单限制
maxActiveBonds: 5           // 最多5个未到期订单
minBondAmount: 300e18       // 最低300U
maxBondAmount: 1000e18      // 最高1000U
bondCooldown: 60            // 冷却60秒
```

### BondPackages
```solidity
// 10天套餐
package10Day: {
    duration: 10 days,
    dailyRate: 60,          // 0.6% (60/10000)
    rateIncrease: 0,        // 不增长
    maxRate: 60
}

// 30天套餐
package30Day: {
    duration: 30 days,
    initialRate: 120,       // 1.2% (120/10000)
    rateIncrease: 10,       // 每60天增加0.1%
    maxRate: 140,           // 最高1.4%
    maxIncreases: 2         // 最多增长2次
}

// 60天套餐
package60Day: {
    duration: 60 days,
    initialRate: 140,       // 1.4% (140/10000)
    rateIncrease: 10,       // 每60天增加0.1%
    maxRate: 160,           // 最高1.6%
    maxIncreases: 2         // 最多增长2次
}
```

### RewardDistributor
```solidity
// 动态奖励分配（来源：50%复投利息）
nodeReward: 8%         // NodeReward.sol
referralReward: 15%    // ReferralReward.sol
performanceReward: 50% // PerformanceReward.sol (Merkle Proof)
lpReward: 15%          // LPReward.sol
dynamicTax: 7%         // DynamicTax.sol
bombPool: 5%           // BombPool.sol
```

### BombPool
```solidity
// 时区配置
timezone: "UTC"

// 分配规则
distributableRatio: 80%  // 80%当日分配，20%留下期
trigger2pmTime: 14       // 14:00 UTC
trigger6pmTime: 18       // 18:00 UTC
minuteRewardStart: 6     // 06:00 UTC
minuteRewardEnd: 24      // 24:00 UTC

// 奖励比例
bomb2pmShare: 40%        // 14:00爆破分40%
bomb6pmShare: 40%        // 18:00爆破分40%
minuteRewardShare: 20%   // 时间奖励分20%

// 用户触发激励
triggerRewardRate: 50    // 0.5% (50/10000)
```

### UserWallet
```solidity
// 升级方案
proxyType: "UUPS"        // 可升级代理

// 授权管理
authorizationType: "Dynamic"  // 动态授权（管理员可添加/移除）

// 初始授权合约
authorizedContracts: [
    "BondCore",
    "LCVToken",
    "NodeManager"
    // 可后续通过管理员添加
]
```

### PriceOracle
```solidity
// EPH-USDT 池（Pancake v3）
ephUsdtPool: <待部署后填写>
ephUsdtFee: 2500  // 0.25%费率档（或其他）

// LCV-EPH 池（Pancake v2）
lcvEphPair: <待部署后填写>

// 价格类型
priceType: "SPOT"  // MVP使用现货价，后续可升级到TWAP
```

---

## 四、权限配置（多签）

### Gnosis Safe 多签地址

```solidity
// 所有需要配置多签的角色
treasury: <Gnosis Safe 地址>      // 国库
owner: <Gnosis Safe 地址>         // 最高权限
operator: <Gnosis Safe 地址>      // 运营权限（法币购买节点）
admin: <Gnosis Safe 地址>         // 管理员权限

// 多签配置建议
signers: [
    <地址1>,
    <地址2>,
    <地址3>
]
threshold: 2  // 3个签名者，至少2个确认
```

---

## 五、部署顺序

### Phase 1: 基础代币
```
1. EPHToken
2. LCVToken
3. Treasury (Gnosis Safe)
```

### Phase 2: 价格 & 流动性
```
4. 创建 EPH-USDT v3 池（外部，用户充值）
5. 创建 LCV-EPH v2 池（项目方充值 2000万 LCV）
6. PriceOracle（配置池子地址）
```

### Phase 3: UserWallet 层
```
7. UserWallet 实现合约
8. UserWalletFactory（UUPS Proxy）
```

### Phase 4: 账号 & 节点
```
9. AccountManager
10. NodeManager
```

### Phase 5: 债券系统
```
11. BondPackages
12. BondRelease
13. BondCore
```

### Phase 6: 奖励系统
```
14. NodeReward
15. ReferralReward
16. PerformanceReward
17. LPReward
18. DynamicTax
19. BombPool
20. RewardDistributor（协调器）
```

### Phase 7: 交互层
```
21. LiquidityManager
22. InteractionContract
```

### Phase 8: 初始化
```
23. 配置所有合约依赖关系
24. 充值 2500万 EPH 到 InteractionContract
25. 配置 LCVToken 的税收接收地址
26. 批量导入历史数据（测试网先导100个账号）
27. 设置权限（多签）
```

---

## 六、历史数据导入策略

### 测试网（验证流程）
```solidity
// 第一批：验证基础功能
accounts: 100        // 100个测试账号
nodes: 50            // 50个测试节点
method: "分批导入"   // 每批50个

// 脚本函数
AccountManager.syncHistoricalAccounts([...100个地址])
NodeManager.syncHistoricalNodes([...50个地址和份数])
```

### 主网（根据实际数据）
```solidity
// 策略：分多次交易
batchSize: 50-100    // 每批50-100个
gasLimit: 8000000    // 每批不超过800万gas
估算成本: 每批约$10-20 BSC（根据gas价格）
```

---

## 七、测试网水龙头

```bash
# BSC 测试网 BNB
https://testnet.binance.org/faucet-smart

# 备用水龙头
https://testnet.bnbchain.org/faucet-smart
```

---

## 八、开发环境设置

```bash
# Foundry 版本
foundry-version: latest

# 依赖库
forge install OpenZeppelin/openzeppelin-contracts
forge install OpenZeppelin/openzeppelin-contracts-upgradeable
forge install pancakeswap/pancake-v3-core
forge install pancakeswap/pancake-v2-core

# 环境变量 (.env)
PRIVATE_KEY=<部署私钥>
BSC_TESTNET_RPC=https://data-seed-prebsc-1-s1.binance.org:8545/
BSCSCAN_API_KEY=<用于验证合约>

TREASURY_ADDRESS=<国库多签地址>
OWNER_ADDRESS=<Owner多签地址>
OPERATOR_ADDRESS=<运营方多签地址>
```

---

## 九、Gas 费用预估（BSC 测试网）

```
合约部署（21个合约）:
  - 简单合约（Token）: ~2M gas × 21 ≈ 42M gas
  - 复杂合约（Proxy）: ~4M gas × 4 ≈ 16M gas
  - 总计: ~58M gas ≈ $20-50（测试网免费）

初始化交易:
  - 配置依赖: ~500k gas
  - 充值资金: ~200k gas
  - 导入数据（100个）: ~5M gas
  - 总计: ~6M gas ≈ $2-5

主网预估:
  - 部署 + 初始化: $50-100
  - 实际数据导入: $50-200（取决于数量）
```

---

## 十、监控 & 运维

### Bot 服务器要求
```bash
# 最低配置
CPU: 1 core
RAM: 1GB
存储: 10GB
网络: 稳定网络连接
成本: ~$5/月（VPS）

# Bot 功能
1. 每日 14:30 UTC 检查并触发 distribute2pm()
2. 每日 18:30 UTC 检查并触发 distribute6pm()
3. 监控 InteractionContract EPH/LCV 余额
4. 余额预警（低于阈值发邮件/Telegram）
```

### 监控指标
```
1. InteractionContract EPH 余额
2. InteractionContract LCV 预存池余额
3. 未偿还债券总额
4. LCV 价格波动
5. 每日买盘触发情况
6. Gas 价格监控
```

---

## 十一、安全检查清单

- [ ] 所有关键合约使用 UUPS Proxy（可升级）
- [ ] 所有权限使用 Gnosis Safe 多签
- [ ] PriceOracle 使用安全的价格源
- [ ] 控价机制正确实现（5%阈值）
- [ ] 节点转移逻辑正确（账号修改时）
- [ ] 历史数据导入有时间锁保护
- [ ] 单元测试覆盖率 > 80%
- [ ] 主网部署前必须审计

---

## 十二、审计准备

### 审计时间
- 代码完成后：1-2周准备
- 审计周期：2-4周
- 修复问题：1-2周
- 总计：4-8周

### 审计预算
- 中等公司：$10k-20k
- 推荐公司：CertiK, SlowMist, PeckShield
- BSC 生态审计公司

---

**✅ 所有配置已确认，可以开始开发！**

下一步：开始编写合约代码

