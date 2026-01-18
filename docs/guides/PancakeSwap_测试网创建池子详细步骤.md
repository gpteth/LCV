# PancakeSwap 测试网手动创建池子详细步骤

> 本指南将详细说明如何在 PancakeSwap 测试网上手动创建所需的流动性池

## 📋 需要创建的池子

1. **EPH-USDT v3 池**（用于 PriceOracle 读取 EPH 价格）
2. **LCV-EPH v2 Pair**（用于 PriceOracle 读取 LCV 价格）

---

## 🔧 准备工作

### 1. 连接钱包到 BSC 测试网

#### 在 MetaMask 中添加 BSC 测试网

1. 打开 MetaMask
2. 点击网络下拉菜单 → "添加网络" → "手动添加网络"
3. 填入以下信息：

```
网络名称: BSC Testnet
RPC URL: https://data-seed-prebsc-1-s1.binance.org:8545/
Chain ID: 97
货币符号: BNB
区块浏览器: https://testnet.bscscan.com/
```

4. 点击"保存"

#### 验证连接

- 确保 MetaMask 显示 "BSC Testnet"
- 确保钱包有足够的 BNB（用于 gas 费，建议至少 0.5 BNB）

### 2. 准备代币

确保你的钱包中有：
- **EPH Token**（你的代币地址）
- **LCV Token**（你的代币地址）
- **USDT**（BSC 测试网 USDT: `0x337610d27c682E347C9cD60BD4b3b107C9d34dDd`）
- **BNB**（用于支付 gas 费）

### 3. 获取代币地址

从你的部署文件中获取：

```bash
# 查看部署文件
cat deployments.bsc_testnet.json
```

你的代币地址：
- EPH Token: `0x19998e603d24C1597C6c6178a380e36Da2302c00`
- LCV Token: `0xf82c27DD09f4D5Bd72bef327CDC8a7E86036344d`
- USDT: `0x337610d27c682E347C9cD60BD4b3b107C9d34dDd`（BSC 测试网标准地址）

---

## 📝 步骤 1: 创建 EPH-USDT v3 池

### 1.1 访问 PancakeSwap 测试网

1. 打开浏览器，访问：**https://pancakeswap.finance/**
2. **重要**：确保 MetaMask 已连接到 **BSC Testnet**（不是主网）
3. 如果显示主网，点击右上角的网络切换，选择 "BSC Testnet"

### 1.2 进入流动性管理页面

1. 点击顶部菜单 **"Trade"** → **"Liquidity"**
2. 或直接访问：https://pancakeswap.finance/liquidity

### 1.3 添加流动性

1. 点击 **"Add Liquidity"** 按钮
2. 选择 **"V3"** 标签（如果默认是 V2，需要切换到 V3）

### 1.4 选择代币对

1. **第一个代币（Token 0）**：
   - 点击代币选择框
   - 如果 EPH 不在列表中，点击 **"Import token"** 或 **"Manage tokens"**
   - 在 "Token address" 中输入你的 EPH Token 地址：
     ```
     0x19998e603d24C1597C6c6178a380e36Da2302c00
     ```
   - 点击 "Import" 确认

2. **第二个代币（Token 1）**：
   - 点击代币选择框
   - 选择 **USDT**（如果不在列表中，输入 USDT 地址：`0x337610d27c682E347C9cD60BD4b3b107C9d34dDd`）

### 1.5 设置价格范围

1. **选择费率档位**：
   - 建议选择 **0.25%**（适合稳定币对）
   - 或根据你的需求选择其他费率

2. **设置初始价格**：
   - 如果池子不存在，需要设置初始价格
   - 例如：1 EPH = 0.1 USDT（根据你的需求调整）
   - 价格会显示为 "Current Price"

3. **设置价格范围**：
   - **全范围（Full Range）**：最简单，流动性分布在整个价格范围
   - **自定义范围**：可以设置最小和最大价格
   - 建议：第一次创建使用全范围

### 1.6 输入流动性数量

1. 输入你想提供的 **EPH 数量**
2. 输入你想提供的 **USDT 数量**
3. 系统会自动计算比例
4. 例如：
   - 1000 EPH
   - 100 USDT（如果价格是 1 EPH = 0.1 USDT）

### 1.7 授权代币（首次需要）

1. 如果代币未授权，会提示 "Approve EPH" 或 "Approve USDT"
2. 点击 **"Approve"** 按钮
3. 在 MetaMask 中确认交易
4. 等待交易确认

### 1.8 创建池子并添加流动性

1. 点击 **"Add"** 或 **"Supply"** 按钮
2. 在 MetaMask 中确认交易
3. 等待交易确认（可能需要几分钟）

### 1.9 记录池子地址

创建成功后，可以通过以下方式获取池子地址：

**方法 1：通过 PancakeSwap UI**
1. 在流动性页面查看你的头寸
2. 点击池子详情
3. 在 URL 或页面信息中找到池子地址

**方法 2：通过区块浏览器**
1. 在 BSCScan 上查看创建池子的交易
2. 在交易详情中找到 "Pool Created" 事件
3. 事件中的地址就是池子地址

**方法 3：通过合约查询（需要知道参数）**
```bash
# V3 池地址是确定性的（CREATE2）
# 需要知道：token0, token1, fee
# 可以使用在线工具或脚本计算
```

---

## 📝 步骤 2: 创建 LCV-EPH v2 Pair

### 2.1 切换到 V2

1. 在流动性页面，确保选择 **"V2"** 标签（不是 V3）

### 2.2 选择代币对

1. **第一个代币**：
   - 选择或导入 **LCV Token**
   - 地址：`0xf82c27DD09f4D5Bd72bef327CDC8a7E86036344d`

2. **第二个代币**：
   - 选择或导入 **EPH Token**
   - 地址：`0x19998e603d24C1597C6c6178a380e36Da2302c00`

### 2.3 输入流动性数量

1. 输入 **LCV 数量**（例如：10000 LCV）
2. 输入 **EPH 数量**（例如：1000 EPH）
3. 系统会自动计算比例

### 2.4 授权和创建

1. 如果代币未授权，先点击 "Approve" 授权
2. 点击 **"Supply"** 按钮
3. 在 MetaMask 中确认交易
4. 等待交易确认

### 2.5 记录 Pair 地址

**方法 1：通过 MetaMask**
- 创建成功后，你会在 MetaMask 中看到新增的 LP Token
- LP Token 的地址就是 Pair 地址

**方法 2：通过区块浏览器**
- 在 BSCScan 上查看创建交易
- 找到 "Pair Created" 事件
- 事件中的地址就是 Pair 地址

**方法 3：通过合约查询**
```bash
# 查询 V2 Pair 地址
cast call 0x6725F303b657a9451d8BA641348b6761A6CC7a17 \
  "getPair(address,address)" \
  0xf82c27DD09f4D5Bd72bef327CDC8a7E86036344d \
  0x19998e603d24C1597C6c6178a380e36Da2302c00 \
  --rpc-url bsc_testnet
```

---

## ⚠️ 常见问题

### Q1: 代币不在列表中怎么办？

**解决方法**：
1. 点击代币选择框
2. 点击 "Import token" 或 "Manage tokens"
3. 输入代币合约地址
4. 点击 "Import" 确认

### Q2: 提示 "Insufficient balance"（余额不足）

**解决方法**：
1. 检查钱包中是否有足够的代币
2. 确保代币地址正确
3. 如果是从其他地址转账，确保转账已完成

### Q3: 交易一直 pending（待确认）

**解决方法**：
1. 检查 gas price 是否设置合理
2. 在 MetaMask 中加速交易（提高 gas price）
3. 或取消交易重新发送

### Q4: 如何知道池子创建成功？

**检查方法**：
1. 在 PancakeSwap 流动性页面查看你的头寸
2. 在 BSCScan 上查看交易状态（应该是 "Success"）
3. 检查钱包中是否有 LP Token（V2）或 NFT（V3）

### Q5: 如何获取池子地址？

**V3 池地址**：
- 在 PancakeSwap UI 上查看池子详情
- 或在 BSCScan 上查看创建交易的事件日志

**V2 Pair 地址**：
- LP Token 的地址就是 Pair 地址
- 可以在 MetaMask 中看到新增的 LP Token

---

## 📝 创建后的下一步

### 1. 更新环境变量

创建池子后，将地址添加到 `.env.bsc_testnet.local`：

```bash
EPH_USDT_POOL=0x...  # V3 池地址
LCV_EPH_PAIR=0x...   # V2 Pair 地址
```

### 2. 部署真实的 PriceOracle

```bash
forge script script/deploy/02_DeployOracle.s.sol:DeployOracle \
    --rpc-url bsc_testnet \
    --broadcast \
    --gas-price 2000000000 \
    --legacy \
    -vv
```

### 3. 更新合约配置

部署真实 Oracle 后，需要更新相关合约的配置。

---

## 🎯 快速参考

### 代币地址（你的部署）

```
EPH Token: 0x19998e603d24C1597C6c6178a380e36Da2302c00
LCV Token: 0xf82c27DD09f4D5Bd72bef327CDC8a7E86036344d
USDT: 0x337610d27c682E347C9cD60BD4b3b107C9d34dDd
```

### PancakeSwap 测试网地址

- 网站: https://pancakeswap.finance/
- V2 Factory: `0x6725F303b657a9451d8BA641348b6761A6CC7a17`
- V2 Router: `0xD99D1c33F9fC3444f8101754aBC46c52416550D1`
- V3 NPM: `0x46A15B0b27311cedF172AB29E4f4766fbE7F4364`

### 区块浏览器

- BSCScan Testnet: https://testnet.bscscan.com/

---

## 💡 提示

1. **首次创建建议使用较小的数量**进行测试
2. **确保网络是 BSC Testnet**，不要在主网上操作
3. **保存好池子地址**，后续部署 Oracle 需要用到
4. **如果创建失败**，检查 gas 设置和代币余额

---

需要帮助？如果遇到问题，可以：
1. 检查 BSCScan 上的交易状态
2. 查看 MetaMask 的错误信息
3. 参考 PancakeSwap 官方文档

