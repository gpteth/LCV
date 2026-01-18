# BSC 测试网完整部署指南

> 本指南将帮助你将所有合约部署到 BSC 测试网（Chain ID: 97）

## 📋 目录

1. [准备工作](#准备工作)
2. [部署步骤](#部署步骤)
3. [验证部署](#验证部署)
4. [常见问题](#常见问题)

---

## 准备工作

### 1. 安装依赖

确保已安装以下工具：

- **Foundry**: [安装指南](https://book.getfoundry.sh/getting-started/installation)
- **cast**: Foundry 自带的命令行工具
- **bc**: 用于数值计算（macOS/Linux 通常自带）

```bash
# 检查 Foundry 是否已安装
forge --version
cast --version
```

### 2. 准备钱包和测试币

#### 2.1 创建或导入钱包

你需要一个 BSC 测试网钱包，确保：

- 有足够的 BNB 支付 gas 费（建议至少 0.5 BNB）
- 私钥安全保存，**不要提交到仓库**

#### 2.2 获取测试币

BSC 测试网水龙头：

- [BSC Testnet Faucet](https://testnet.binance.org/faucet-smart)
- [QuickNode Faucet](https://www.quicknode.com/guides/ethereum-development/getting-testnet-tokens)

### 3. 配置环境变量

#### 3.1 创建环境变量文件

```bash
cd "LCV- project"
cp .env.bsc_testnet.example .env.bsc_testnet.local
```

#### 3.2 编辑环境变量

打开 `.env.bsc_testnet.local`，填入以下**必需**配置：

```bash
# 部署者私钥（必须以 0x 开头）
PRIVATE_KEY_HEX=0x你的私钥

# 系统 Owner（建议使用多签地址，测试时可以用部署者地址）
OWNER=0x你的Owner地址

# 国库地址（EOA 或多签）
TREASURY_ADDRESS=0x国库地址

# 流动性接收地址
LIQUIDITY_RECEIVER=0x接收地址

# 临时交互合约地址（部署 LCVToken 时使用，可以用 Owner 地址）
INTERACTION_CONTRACT=0x临时地址
```

**重要提醒**：

- `.env.bsc_testnet.local` 已被 `.gitignore` 忽略，不会提交到仓库
- **绝对不要**将私钥提交到任何公开仓库
- 建议使用专门的测试钱包，不要使用主网钱包

---

## 部署步骤

### 方式一：一键部署（推荐）

使用完整部署脚本，自动按顺序部署所有合约：

```bash
# 完整部署所有合约
bash script/deploy/deploy_all_bsc_testnet.sh

# 如果某些合约已部署，可以跳过
SKIP_TOKEN=1 bash script/deploy/deploy_all_bsc_testnet.sh  # 跳过 Token
SKIP_ORACLE=1 bash script/deploy/deploy_all_bsc_testnet.sh # 跳过 Oracle

# 仅部署 Node 相关
SKIP_TOKEN=1 SKIP_ORACLE=1 SKIP_FULLB2=1 bash script/deploy/deploy_all_bsc_testnet.sh

# 开启合约验证（需要 BSCSCAN_API_KEY）
VERIFY=1 bash script/deploy/deploy_all_bsc_testnet.sh

# 仅打印命令，不执行（用于检查）
DRY_RUN=1 bash script/deploy/deploy_all_bsc_testnet.sh
```

### 方式二：分步部署

如果你想手动控制每个步骤：

#### 步骤 1: 部署 Token

```bash
# 确保环境变量已配置
source .env.bsc_testnet.local

# 转换私钥格式
export PRIVATE_KEY=$(cast to-dec "$PRIVATE_KEY_HEX")

# 部署 Token
forge script script/deploy/01_DeployTokens.s.sol:DeployTokens \
    --rpc-url bsc_testnet \
    --broadcast \
    -vv
```

部署完成后，记录 `EPHToken` 和 `LCVToken` 地址。

#### 步骤 2: 创建流动性池

在部署 Oracle 之前，需要先创建以下池子：

1. **EPH-USDT v3 池**（用于 Oracle 读取 EPH 价格）
   - 访问 [PancakeSwap Testnet](https://pancakeswap.finance/)
   - 创建 EPH/USDT v3 池
   - 记录池子地址

2. **LCV-EPH v2 Pair**（用于 Oracle 读取 LCV 价格）
   - 在 PancakeSwap 上创建 LCV/EPH v2 交易对
   - 记录 Pair 地址

#### 步骤 3: 部署 Oracle

```bash
# 在 .env.bsc_testnet.local 中设置池子地址
# EPH_USDT_POOL=0x...
# LCV_EPH_PAIR=0x...

forge script script/deploy/02_DeployOracle.s.sol:DeployOracle \
    --rpc-url bsc_testnet \
    --broadcast \
    -vv
```

#### 步骤 4: 部署 Full B2

```bash
# 确保已设置所有依赖地址
forge script script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2 \
    --rpc-url bsc_testnet \
    --broadcast \
    -vv
```

这会部署：
- InteractionContract
- RewardDistributor
- LiquidityManager
- UserWallet 相关
- AccountManager
- BondPackages + BondCore
- OnchainRewardsController
- ReferralReward / PerformanceReward / BombPool

#### 步骤 5: 部署 NodeManager + NodeReward

```bash
# 设置 deployments.json 路径
export DEPLOYMENTS_JSON=./deployments.bsc_testnet.json

# 部署 Node 相关
bash keeper/deploy_node_reward.sh
```

#### 步骤 6: 部署 Node Shop（可选）

```bash
# 部署 BuyNode 和 ThreeBuyNode
bash keeper/deploy_node_shop.sh
```

**注意**：在 BSC 测试网上，你可能想使用真实的 USDT 地址而不是 Mock。可以在脚本执行时选择。

---

## 验证部署

### 1. 检查合约地址

所有部署的合约地址会保存在 `deployments.bsc_testnet.json` 中：

```bash
cat deployments.bsc_testnet.json
```

### 2. 在 BSCScan 上验证

访问 [BSCScan Testnet](https://testnet.bscscan.com/)，输入合约地址查看：

- 合约代码是否已部署
- 交易记录
- 合约状态

### 3. 使用 cast 验证

```bash
# 检查合约代码是否存在
cast code <合约地址> --rpc-url bsc_testnet

# 应该返回非空的字节码，而不是 0x

# 检查 Chain ID
cast chain-id --rpc-url bsc_testnet
# 应该返回 97
```

### 4. 测试合约调用

```bash
# 读取 Token 总供应量
cast call <EPH_TOKEN地址> "TOTAL_SUPPLY()" --rpc-url bsc_testnet

# 读取 Oracle 价格
cast call <PRICE_ORACLE地址> "getEPHPriceUSDT()" --rpc-url bsc_testnet
```

---

## 常见问题

### Q1: 部署失败，提示 "insufficient funds"

**原因**：钱包余额不足

**解决**：
1. 检查余额：`cast balance <你的地址> --rpc-url bsc_testnet`
2. 从水龙头获取更多测试币

### Q2: 部署失败，提示 "nonce too high"

**原因**：本地 nonce 与链上不同步

**解决**：
```bash
# 检查当前 nonce
cast nonce <你的地址> --rpc-url bsc_testnet

# 如果 nonce 过高，可能需要等待或重置
```

### Q3: Oracle 读取价格失败

**原因**：池子没有流动性或地址配置错误

**解决**：
1. 确认池子地址正确
2. 确保池子有足够的流动性
3. 检查 Oracle 构造函数参数

### Q4: 合约验证失败

**原因**：BSCScan API Key 无效或网络问题

**解决**：
1. 检查 `BSCSCAN_API_KEY` 是否正确
2. 可以在部署后手动验证：
   ```bash
   forge verify-contract <合约地址> <合约名> \
       --chain-id 97 \
       --etherscan-api-key <你的API_KEY>
   ```

### Q5: 如何更新前端配置？

部署完成后，将 `deployments.bsc_testnet.json` 的内容复制到前端的 `deployments.json`：

```bash
# 复制到前端目录
cp deployments.bsc_testnet.json lcv-vue-frontend/public/deployments.json
```

### Q6: 如何重新部署某个合约？

如果某个合约部署失败或需要更新：

1. 使用 `SKIP_XXX=1` 跳过已部署的合约
2. 只部署需要更新的部分
3. 手动更新 `deployments.bsc_testnet.json`

---

## 部署后检查清单

- [ ] 所有合约地址已保存到 `deployments.bsc_testnet.json`
- [ ] 在 BSCScan 上验证了主要合约
- [ ] 测试了 Token 转账功能
- [ ] 测试了 Oracle 价格读取
- [ ] 测试了 Bond 下单功能
- [ ] 更新了前端 `deployments.json`
- [ ] 记录了所有重要地址（用于文档）

---

## 下一步

部署完成后，你可以：

1. **配置前端**：更新前端的合约地址配置
2. **测试功能**：在测试网上测试所有功能
3. **准备主网**：确认测试网一切正常后，准备主网部署

---

## 相关文档

- [BSC 测试网部署（一步一步）](./BSC_Testnet_部署一步一步.md)
- [项目配置指南](./CONFIG.md)
- [开发计划](../plans/DEVELOPMENT_PLAN.md)

---

**需要帮助？** 如果遇到问题，请检查：

1. 环境变量是否正确配置
2. 钱包余额是否充足
3. RPC 连接是否正常
4. 合约依赖关系是否正确

