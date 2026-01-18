## 合约钱包卖出：其他来源 + DAPP动态收益来源（均价）+ 盈利税 25%（4/6/10/5）完整例子

> 目的：把“均价怎么记账”和“卖出时如何算盈利税”一次讲清楚，便于你做验收与对照实现。
>
> 关键口径（你已确认）：
> - LCV 来源分两类：**其他来源**（成本视为 0） + **DAPP 动态收益来源**（用“均价成本”判断是否盈利）
> - 卖出顺序：**先卖其他来源**，不够再卖 **DAPP 来源**
> - 卖出扣税顺序：**先扣基础卖税 3%（大1.5% + 小1.5%）**，再对“盈利部分”扣 **盈利税 25%**，并按 **4/6/10/5** 分配
> - U 是**计价单位**（类似“美元计价”），卖出真实拿到的是交易对换出来的币（通常是 EPH），不是 U

---

### 1) DAPP 动态收益来源：均价怎么记账？

#### 1.1 记账字段（概念）

- **dappSourceLCVBalance**：DAPP 来源 LCV 数量（累计）
- **dappSourceTotalCostU**：DAPP 来源总成本（U 计价，累计）
- **dappAvgCostU**：均价（U/LCV）

#### 1.2 每次拿到奖励时（recordDappLCV）怎么记？

假设第 i 次奖励：
- 奖励数量：`amount_i`（LCV）
- 当时价格：`priceU_i`（U/LCV）

那么累计更新：
- `dappSourceLCVBalance += amount_i`
- `dappSourceTotalCostU += amount_i * priceU_i`
- `dappAvgCostU = dappSourceTotalCostU / dappSourceLCVBalance`

> 你可以把它理解成：每次拿奖励都“按当时价格折算成 U 成本”，最后总成本 / 总数量 = 均价。

#### 1.3 一个具体均价例子（两次奖励）

第一次奖励：
- `amount1 = 20 LCV`
- `priceU1 = 2 U/LCV`
- 成本：`cost1 = 20 * 2 = 40 U`

第二次奖励：
- `amount2 = 30 LCV`
- `priceU2 = 3 U/LCV`
- 成本：`cost2 = 30 * 3 = 90 U`

累计：
- `dappSourceLCVBalance = 20 + 30 = 50 LCV`
- `dappSourceTotalCostU = 40 + 90 = 130 U`
- **均价**：`dappAvgCostU = 130 / 50 = 2.6 U/LCV`

---

### 2) 卖出时：如何把“盈利部分”算出来？

卖出时会有一个“当前价格”（来自 Oracle 的 U/LCV）：
- `currentPriceU`

对 **DAPP 来源**，只有当 `currentPriceU > dappAvgCostU` 才算“有盈利”。

一个常用的“盈利比例”写法是：

`profitRatio = (currentPriceU - dappAvgCostU) / currentPriceU`

那么 DAPP 来源的“盈利税基数”（用 LCV 表示）可以按：

`dappProfitBaseLCV = dappNetLCV * profitRatio`

> 注意：这里的 profitRatio 是“价格涨幅占当前价格的比例”，它的作用是把“卖出的 DAPP LCV 里，有多少比例属于盈利部分”算出来。

对 **其他来源**，因为成本视为 0，所以：
- 其他来源“盈利部分”= **全部净额**

---

### 3) 完整卖出例子（其他来源 + DAPP 来源一起卖）

#### 3.1 前置条件

你要卖出：`sellAmount = 100 LCV`

钱包中来源构成：
- **其他来源**：50 LCV（成本视为 0）
- **DAPP 来源**：50 LCV（均价用上面算出来的 2.6 U/LCV）

当前价格：
- `currentPriceU = 4 U/LCV`

卖出顺序：
- 先卖其他来源 50，不够再卖 DAPP 来源 50

#### 3.2 第一步：先扣基础卖税 3%（大1.5% + 小1.5%）

基础卖税：
- `baseTax = 100 * 3% = 3 LCV`
  - 大节点：`1.5 LCV`
  - 小节点：`1.5 LCV`

剩余进入下一步：
- `netAfterBaseTax = 100 - 3 = 97 LCV`

按“先其他后 DAPP”拆分后，我们可以理解成：
- 其他来源净额：`otherNet = 50 - 3 = 47 LCV`
- DAPP 来源净额：`dappNet = 50 LCV`

（这一步的直觉：基础卖税先从“先卖掉的那部分”里扣掉）

#### 3.3 第二步：算“盈利税基数”（LCV 口径）

**A) 其他来源（成本=0）**
- `otherProfitBase = otherNet = 47 LCV`

**B) DAPP 来源（按均价判断是否盈利）**
- `dappAvgCostU = 2.6`
- `currentPriceU = 4`
- 盈利比例：
  - `profitRatio = (4 - 2.6) / 4 = 0.35 = 35%`
- DAPP 盈利税基数：
  - `dappProfitBase = 50 * 35% = 17.5 LCV`

总盈利税基数：
- `profitBaseTotal = 47 + 17.5 = 64.5 LCV`

#### 3.4 第三步：对“盈利税基数”扣 25%（按 4/6/10/5 分配）

盈利税分配比例（合计 25%）：
- 大节点：4%
- 小节点：6%
- IC：10%
- 黑洞：5%

**A) 其他来源盈利税（基数 47）**
- 大节点：`47 * 4% = 1.88`
- 小节点：`47 * 6% = 2.82`
- IC：`47 * 10% = 4.70`
- 黑洞：`47 * 5% = 2.35`
- 合计：`47 * 25% = 11.75 LCV`

**B) DAPP 盈利税（基数 17.5）**
- 大节点：`17.5 * 4% = 0.70`
- 小节点：`17.5 * 6% = 1.05`
- IC：`17.5 * 10% = 1.75`
- 黑洞：`17.5 * 5% = 0.875`
- 合计：`17.5 * 25% = 4.375 LCV`

**盈利税合计扣除**
- 总盈利税：`11.75 + 4.375 = 16.125 LCV`

#### 3.5 第四步：最终进入交易对换出的净量（LCV）

进入交易对的 LCV 数量：
- `netToSwap = netAfterBaseTax - totalProfitTax`
- `netToSwap = 97 - 16.125 = 80.875 LCV`

> 然后这 80.875 LCV 才会去交易对换出 EPH（你真实到手的是 EPH）。

---

### 4) 反例：如果当前价 ≤ 均价，会怎样？

如果 `currentPriceU <= dappAvgCostU`：
- **DAPP 盈利税基数 = 0**
- DAPP 这部分只承担：基础卖税（3%）那一步影响
- 盈利税只会来自“其他来源”（因为其他来源成本=0）


