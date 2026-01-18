# 如何切换到 BSC 测试网

> 本指南说明如何在 PancakeSwap 和 MetaMask 中切换到 BSC 测试网

## 🔍 当前状态检查

从你的截图可以看到：
- URL: `pancakeswap.finance/swap?chain=bsc`（这是**主网**）
- 右上角显示：**BNB Chain**（主网）
- 钱包已连接：`0x64FC...5E5E`

需要切换到 **BSC Testnet**（测试网）。

---

## 方法一：在 MetaMask 中切换网络（推荐）

### 步骤 1: 打开 MetaMask

1. 点击浏览器右上角的 MetaMask 图标（狐狸头像）
2. 打开 MetaMask 扩展

### 步骤 2: 切换网络

1. 点击 MetaMask 顶部显示的网络名称（当前应该是 "BNB Chain"）
2. 在下拉菜单中选择 **"BNB Chain Testnet"** 或 **"BSC Testnet"**
3. 如果列表中没有测试网，需要先添加（见下方"添加测试网"）

### 步骤 3: 验证切换成功

- MetaMask 顶部应该显示 "BNB Chain Testnet" 或 "BSC Testnet"
- 网络名称旁边应该显示 Chain ID: 97

---

## 方法二：在 PancakeSwap 中切换网络

### 步骤 1: 点击网络选择器

1. 在 PancakeSwap 页面右上角，找到显示 **"BNB Chain"** 的下拉菜单
2. 点击这个下拉菜单

### 步骤 2: 选择测试网

1. 在下拉菜单中查找 **"BNB Smart Chain Testnet"** 或 **"BSC Testnet"**
2. 点击选择

### 步骤 3: 确认切换

- 如果 MetaMask 弹出确认窗口，点击 "Switch network"（切换网络）
- 页面应该刷新，URL 可能会变化

---

## 方法三：直接访问测试网 URL

### 使用测试网专用 URL

1. 在浏览器地址栏输入：
   ```
   https://pancakeswap.finance/?chain=bscTestnet
   ```
   或
   ```
   https://pancakeswap.finance/?chain=97
   ```

2. 如果 MetaMask 提示切换网络，点击确认

---

## 如果测试网不在列表中（添加测试网）

### 在 MetaMask 中添加 BSC 测试网

1. 打开 MetaMask
2. 点击网络下拉菜单 → **"添加网络"** → **"手动添加网络"**
3. 填入以下信息：

```
网络名称: BNB Smart Chain Testnet
RPC URL: https://data-seed-prebsc-1-s1.binance.org:8545/
Chain ID: 97
货币符号: tBNB
区块浏览器: https://testnet.bscscan.com/
```

4. 点击 **"保存"**

---

## ✅ 验证是否切换成功

### 检查点 1: MetaMask

- ✅ 顶部显示 "BNB Chain Testnet" 或 "BSC Testnet"
- ✅ Chain ID 显示为 97
- ✅ 货币符号显示为 tBNB

### 检查点 2: PancakeSwap

- ✅ 右上角显示 "BNB Smart Chain Testnet" 或 "BSC Testnet"
- ✅ URL 可能包含 `chain=bscTestnet` 或 `chain=97`
- ✅ 页面可能显示不同的代币列表（测试网代币）

### 检查点 3: 余额显示

- ✅ 如果之前在主网有余额，测试网余额可能不同（或为 0）
- ✅ 这是正常的，因为主网和测试网是独立的

---

## 🎯 快速切换步骤（总结）

**最简单的方法：**

1. 点击 MetaMask 图标
2. 点击顶部网络名称
3. 选择 **"BNB Chain Testnet"**
4. 如果提示，点击 "Switch network"
5. 刷新 PancakeSwap 页面

---

## ⚠️ 常见问题

### Q1: 切换后页面没有变化？

**解决方法：**
- 刷新浏览器页面（F5 或 Cmd+R）
- 或重新访问 PancakeSwap

### Q2: MetaMask 提示 "网络不匹配"？

**解决方法：**
- 确保 MetaMask 中的网络是 "BNB Chain Testnet"（Chain ID: 97）
- 如果还是提示，尝试断开钱包重新连接

### Q3: 找不到测试网选项？

**解决方法：**
- 按照"添加测试网"的步骤手动添加
- 确保 Chain ID 是 97

### Q4: 切换后余额为 0？

**解决方法：**
- 这是正常的！主网和测试网的余额是独立的
- 如果需要测试网代币，从水龙头获取：
  - https://testnet.binance.org/faucet-smart

---

## 📝 下一步

切换到测试网后，你可以：

1. **创建流动性池**
   - Trade → Liquidity → Add Liquidity
   - 参考：`docs/guides/PancakeSwap_测试网创建池子详细步骤.md`

2. **测试代币交易**
   - 在 Swap 页面测试代币交换

3. **查看测试网上的合约**
   - 在 BSCScan 测试网上查看你的合约：
     https://testnet.bscscan.com/

---

## 💡 提示

- **主网和测试网是分开的**，切换网络不会影响主网资产
- **测试网代币是免费的**，可以从水龙头获取
- **测试网用于开发和测试**，不要使用真实资金

