# BSC 测试网部署（一步一步，保留 Anvil 不影响）

> 目标：把合约部署到 **BSC Testnet（chainId=97）**，同时你本地的 **Anvil 双节点脚本继续保留可用**。

## 0) 先说明“你要部署哪一套”

你的仓库里有两类脚本：

- **本地 Anvil 用**：`script/dev/up-anvil-dual.sh`（会启动 31337/31338 并本地部署）
- **测试网用（BSC Testnet）**：`script/deploy/*.s.sol`

你现在要的是 **测试网部署**，建议直接用“全量一键部署”脚本：

- `script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2`

它会把地址写到：

- `testdata/deploy_full_bond_b2.json`

然后我们额外把它归档到 `deployments/` 目录，方便留存。

---

## 1) 准备：钱包、测试币、私钥（很重要）

### 1.1 你需要有 BSC 测试网的 BNB

因为部署要付 gas。你可以用水龙头领一点 BNB（只要够部署）。

### 1.2 私钥不要写进仓库

推荐做法：

1. 用模板文件创建本地环境变量文件（它不会被 git 提交）：

```bash
cp env.bsc_testnet.example .env.bsc_testnet.local
```

2. 编辑 `.env.bsc_testnet.local`，填入你的：
   - `PRIVATE_KEY_HEX`
   - `OWNER`
   - `TREASURY_ADDRESS`
   - 以及 Token/Oracle/Pair 等地址

> 提醒：`.gitignore` 已经忽略 `.env` 和 `.env.*`，所以 `.env.bsc_testnet.local` 默认不会进 git。

---

## 2) 明确依赖：为什么需要 Pair/Oracle 地址？

`DeployFullBondB2` 不是从 0 部署所有外部东西，它需要你提前准备好：

- `EPH_TOKEN`、`LCV_TOKEN`：代币地址
- `LCV_EPH_PAIR`：Pancake v2 的 LCV/EPH Pair（也是 LP token）
- `PRICE_ORACLE`：价格预言机合约地址（读取 v2/v3 池的价格，或使用 mock）

这些是“外部依赖”，原因是：

- DEX 的池子/Pair 通常需要你在 Pancake UI 或 Factory 合约上创建
- Oracle 需要知道“池子/Pair 地址”才能读价格

---

## 3) 两条路线（你选一种）

### 路线 A（推荐）：你已经有 Token/Oracle/Pair 地址 → 直接一键部署 FullB2

1. 填好 `.env.bsc_testnet.local`
2. 运行独立部署脚本：

```bash
bash script/deploy/bsc_testnet_deploy_fullb2.sh
```

它会做：

- 校验必须的环境变量
- 把 `PRIVATE_KEY_HEX (0x...)` 转成 Foundry 需要的 `PRIVATE_KEY (十进制)`
- 执行：
  - `forge script script/deploy/05_DeployFull_Bond_B2.s.sol:DeployFullBondB2 --rpc-url bsc_testnet --broadcast`
- 归档输出：
  - `deployments/bsc_testnet_fullb2_YYYYmmdd-HHMMSS.json`

> 你也可以先 Dry Run（只打印命令不广播）：

```bash
DRY_RUN=1 bash script/deploy/bsc_testnet_deploy_fullb2.sh
```

### 路线 B：从 0 开始（部署 Token → 建池/建 Pair → 部署 Oracle → 再 FullB2）

1) 部署 Token（脚本：`01_DeployTokens.s.sol`）

- 你需要先准备：
  - `TREASURY_ADDRESS`
  - `LIQUIDITY_RECEIVER`
  - `INTERACTION_CONTRACT`（这里是一个“临时占位地址”，后续 FullB2 会部署真正的 InteractionContract）

2) 创建池/Pair（通常要手动）

- EPH/USDT v3 池（给 Oracle 用）
- LCV/EPH v2 Pair（给 Oracle + LiquidityManager 用）

3) 部署 Oracle（脚本：`02_DeployOracle.s.sol`）

- 你需要：
  - `EPH_USDT_POOL`
  - `LCV_EPH_PAIR`
  - `USDT_TOKEN`

4) 最后再走路线 A 部署 FullB2

---

## 4) 部署后怎么验证“真的在测试网上了”

最简单的验证方法（读链）：

- 用 `cast chain-id --rpc-url bsc_testnet` 应该是 `97`
- 用 `cast code <合约地址> --rpc-url bsc_testnet` 输出不应是 `0x`

---

## 5) 常见坑（新手最容易卡在这里）

- **私钥格式不对**：脚本要求 `PRIVATE_KEY_HEX` 必须 `0x` 开头
- **RPC 连错网络**：一定确认 `chainId=97`
- **Pair/Pool 没建 / 没流动性**：Oracle 读价格可能会失败（脚本里会提示 warning）
- **OWNER 用了多签**：很多 `owner-only` 配置需要你用多签再补执行（脚本里部分操作用 try/catch 会静默跳过）


