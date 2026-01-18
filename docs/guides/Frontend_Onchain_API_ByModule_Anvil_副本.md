# 前端 API 接口文档（按业务模块组织｜Anvil）

> 适用：你当前仓库这套 **Bond + B2 On-chain Rewards**，跑在 **本地 Anvil**。  
> 目标：让真实前端同学“照文档接接口 + 按流程串起来”就能跑通。

---

## 1) 前端先拿到的 3 个东西（不然无法调用）

- **局域网其它电脑访问你的 Anvil**：用你这台机器的**内网 IP**（例如你当前是 `192.168.110.83`），所以给前端的 RPC_URL 是：`http://192.168.110.83:8558`
- **CHAIN_ID**：例如 `31337`
- **部署地址 JSON（地址簿）**
  - **推荐（Vue 前端）**：`lcv-vue-frontend/public/deployments.json`
    - 这是“最终给前端用的地址簿”，会把以下两份 Foundry 输出**合并 + 做 key 映射**后生成：
      - `testdata/deploy_local_deps.json`：Token/Oracle/Pair/Router
      - `testdata/deploy_full_bond_b2.json`：业务合约（AM/BC/IC/RD/Reward 模块等）
    - 同步命令：`bash script/frontend/SyncVueFrontendDeployments.sh`
  - **兼容（旧 React 前端）**：`lcv-frontend/public/deploy_local_deps.json` + `lcv-frontend/public/deploy_full_bond_b2.json`
    - 同步命令：`bash script/frontend/SyncFrontendDeployments.sh`

> 说明：如果你**重启/重置了 Anvil**，所有合约地址都会变化，需要**重新部署 + 重新同步地址簿**，否则前端 eth_call 会出现 `value="0x"`（BAD_DATA）。

### 1.0 一键：双链（31337/31338）启动 + 部署 + 同步前端 deployments（推荐）

仓库已提供脚本，帮你一次性完成：
- 启动 2 个 Anvil 节点：
  - `8558 / chainId=31337`
  - `8559 / chainId=31338`
- 分别部署本地依赖 + 全套合约
- 同步 Vue 前端地址簿：
  - `lcv-vue-frontend/public/deployments.json`（31337）
  - `lcv-vue-frontend/public/deployments-8559.json`（31338）

执行：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash script/dev/up-anvil-dual.sh
```

停止（按端口杀掉 anvil）：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash script/dev/down-anvil-dual.sh
```

前端切链（在页面“设置”里）：
- 连 31337：`RPC=http://127.0.0.1:8558`，`chainId=31337`，`deploymentsUrl=/deployments.json`
- 连 31338：`RPC=http://127.0.0.1:8559`，`chainId=31338`，`deploymentsUrl=/deployments-8559.json`

### 1.1 局域网给别人用 Anvil（你需要怎么启动 & 对方怎么验证）

你这台跑 Anvil 的电脑：

```bash
anvil --host 0.0.0.0 --port 8558 --chain-id 31337 --timestamp 0
```

局域网其它电脑（对方）验证是否连通：

```bash
cast block-number --rpc-url http://192.168.110.83:8558
```

如果不通，优先检查：

- 你电脑的防火墙是否放行 `8558`
- 对方是否与您在同一局域网网段

ABI 来源（你已补齐最小 ABI，真实前端可直接拷贝）：

- 最小 ABI 文件（Vue 前端）：`lcv-vue-frontend/src/lib/abis.ts`
- 最小 ABI 文件（旧 React 前端）：`lcv-frontend/src/lib/abis.ts`

---

## 2) 权限/角色（必须先理解，否则一堆“点不了/报错”）

- **user**：EOA（MetaMask 账号）
- **wallet**：`UserWallet` 合约（每个 user 对应一个 wallet）
- **owner（系统管理员）**：部署时的 owner（常见是 Anvil 第 1 个账号 `0xf39...`）

### 2.1 user 必须知道自己的 wallet

流程固定：

- `wallet = AccountManager.getWallet(user)`

### 2.2 owner-only 的典型操作（真实前端必须做“管理后台 Tab”）

这些只能 owner 调用：

- `RewardDistributor.finalizeDay(day)`
- `ReferralReward.computeDay(day, maxUsers)`
- `PerformanceReward.computeWeights(day, maxUsers)`
- `PerformanceReward.distributePending(day, maxUsers)`
- `BombPool.settleAt14(payoutDay)` / `BombPool.settleAt18(payoutDay)` / `BombPool.settleMinute(payoutDay)`
- `NodeReward.computeDay(day, maxHolders)`
- 代币开关/白名单：`LCVToken.setBuyEnabled / setSellEnabled / setTaxExempt / setPair / setTaxReceivers / setNodeManager`

常见提示：

- `unknown custom error 0x118cdaa7` ≈ OZ v5 `OwnableUnauthorizedAccount` → **当前账号不是 owner**

---

## 3) Day / T+1（所有奖励都“按天”）

- `day = floor(block.timestamp / 86400)`
- `InteractionContract.currentDay()` 返回当前 day
- **T+1 兑付**：只能兑付 `dayNow-1`

常见 revert：

- `IC: too early`：没到 T+1
- `IC: no reinvest U`：当天 `dailyReinvestU[day]==0`
- `IC: already redeemed`：该 day 已兑付过

---

## 4) 按业务模块写接口（前端不需要知道仓库目录）

---

## 4.1 代币模块（EPH / LCV：发币、开关、白名单）

### 4.1.1 `EPHToken`（key：`EPH_TOKEN`）

**发币（给测试账号打币）**的真实含义：

- EPH **没有 mint**，部署时一次性把总量铸造给 `MANAGEMENT`
- 所以“发币”= 让 `MANAGEMENT` 地址 `transfer(to, amount)`

前端常用接口：

- **view**
  - `function MANAGEMENT() view returns (address)`
    - **返回值**
      - `management (address)`：EPH 初始铸造接收地址（持有全部/大部分 EPH）
  - `function TOTAL_SUPPLY() view returns (uint256)`
    - **返回值**
      - `total (uint256)`：总量（18 位精度）
  - `function balanceOf(address account) view returns (uint256)`
    - **入参**
      - `account (address)`：查询地址
    - **返回值**
      - `balance (uint256)`：余额（18 位精度）
- **tx**
  - `function transfer(address to, uint256 amount) returns (bool)`
    - **入参**
      - `to (address)`：接收地址
      - `amount (uint256)`：数量（18 位精度）
    - **返回值**
      - `ok (bool)`：ERC20 标准返回值

### 4.1.2 `LCVToken`（key：`LCV_TOKEN`）

你提的限制在合约里的落点：

- **交易开关（默认只能卖不能买）**
  - `buyEnabled=false`（默认）
  - `sellEnabled=true`（默认）
  - owner：`setBuyEnabled(bool)` / `setSellEnabled(bool)`
- **白名单**
  - 字段名：`taxExempt(address)`（免税/白名单）
  - owner：`setTaxExempt(account, true/false)`
- **白名单“无滑点”口径**
  - 代码实现是：**免税 + 绕过买入开关**
  - AMM 的“价格滑点”仍由池子储备决定，Token 合约无法让 AMM 真正 0 滑点

前端常用接口：

- **view**
  - `pair()`
  - `buyEnabled()` / `sellEnabled()`
  - `taxExempt(account)`
  - `bigNodeTaxReceiver()` / `smallNodeTaxReceiver()`
  - `nodeManager()` / `autoDistributeNodeTax()`
- **owner tx（管理后台）**
  - `setPair(pair)`（只能设置一次）
  - `setBuyEnabled(bool)` / `setSellEnabled(bool)`
  - `setTaxExempt(account,bool)`
  - `setTaxReceivers(big, small)`
  - `setNodeManager(nm)` / `setAutoDistributeNodeTax(bool)`

**LCV 发币（给测试账号打 LCV）**：

- LCV 也不提供 mint（固定总量铸造），所以同样是从初始持币地址 `transfer`
- 实务上常从 `InteractionContract` 持有的那 100 万 LCV 给测试账号转一些即可

---

## 4.2 账号与钱包模块（AccountManager / UserWallet）

### 4.2.1 `AccountManager`（key：`AccountManager`）

用途：注册 + 推荐关系 + 绑定 wallet。

接口明细：

- **tx**
  - `function register(address referrer) returns (address wallet)`
    - **入参**
      - `referrer (address)`：推荐人；允许 `0x0` 表示无推荐人；否则必须已注册
    - **返回值**
      - `wallet (address)`：系统为该 user 绑定/创建的 `UserWallet` 地址
- **view**
  - `function isRegistered(address user) view returns (bool)`
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `registered (bool)`：是否已注册
  - `function getWallet(address user) view returns (address wallet)`
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `wallet (address)`：用户的钱包合约地址（未注册通常为 0）
  - `function getReferrer(address user) view returns (address referrer)`
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `referrer (address)`：推荐人 EOA（无则 0）

前端典型用法：

1) 连接钱包后：`isRegistered(user)`
2) 未注册 → 输入 referrer → `register(referrer)`
3) 注册后/刷新：`wallet = getWallet(user)`

### 4.2.2 `UserWallet`（由 `AccountManager.getWallet(user)` 得到）

用途：用户资产容器 + LCV 来源记账（other / dapp）+ 卖出扣税入口。

接口明细（前端常用）：

- **view**
  - `function user() view returns (address)`
    - **返回值**
      - `user (address)`：该钱包绑定的 EOA（业务操作者）
  - `function balanceOfEPH() view returns (uint256)`
    - **返回值**
      - `balance (uint256)`：钱包里 EPH 余额（18 位）
  - `function balanceOfLCV() view returns (uint256)`
    - **返回值**
      - `balance (uint256)`：钱包里 LCV 总余额（18 位）
  - `function internalInterestU() view returns (uint256)`
    - **返回值**
      - `u (uint256)`：内部利息/收益（U，18 位）。用于 `useInternal=true` 扣款
  - `function otherSourceLCVBalance() view returns (uint256)`
    - **返回值**
      - `amount (uint256)`：其他来源 LCV 余额（成本按 0）
  - `function dappSourceLCVBalance() view returns (uint256)`
    - **返回值**
      - `amount (uint256)`：DAPP 来源 LCV 余额
  - `function dappSourceTotalCostU() view returns (uint256)`
    - **返回值**
      - `costU (uint256)`：DAPP 来源累计成本（U，18 位）
  - `function getDappAvgCostU() view returns (uint256)`
    - **返回值**
      - `avgCostU (uint256)`：DAPP 来源均价（U/LCV，18 位；若 dapp 余额为 0 返回 0）

- **tx**
  - `function depositOtherLCV(uint256 amount)`
    - **入参**
      - `amount (uint256)`：数量（LCV，18 位）
    - **前置**
      - 用户 EOA 需先对 `wallet` 做 `LCV.approve(wallet, amount)`
  - `function sellLCV(uint256 sellAmount)`
    - **入参**
      - `sellAmount (uint256)`：卖出数量（LCV，18 位）
    - **效果**
      - 先用 other 来源，不够再用 dapp 来源；实际扣税在 `InteractionContract.executeSellForWallet` 执行

（可选补充，真实前端如果要做更完整的钱包功能）：

- `function depositEPH(uint256 amount)`：把 EPH 转入 wallet（需先 approve）
- `function withdrawEPH(uint256 amount, address to)`：从 wallet 转出 EPH（仅 user 或授权合约）

---

## 4.3 债券模块（BondCore：下单/复投/提现）

### 4.3.1 `BondCore`（key：`BondCore`）

用途：下单（createBond）+ 复投（reinvest）+ 兑付本金/利息。

前端“必须做”的接口：

- **下单**
  - `function canCreateBond(address user, uint256 amountU) view returns (bool ok, string reason)`
    - **入参**
      - `user (address)`：用户 EOA
      - `amountU (uint256)`：下单金额（U，18 位）
    - **返回值**
      - `ok (bool)`：是否可下单
      - `reason (string)`：不可下单时的原因（前端可直接展示）
  - `function createBond(uint8 packageId, uint256 amountU, bool useInternal) returns (uint256 bondId)`
    - **入参**
      - `packageId (uint8)`：0/1/2（不同套餐；0 不可复投）
      - `amountU (uint256)`：下单金额（U，18 位；最小 300e18）
      - `useInternal (bool)`：true=用钱包 internalInterestU 扣；false=EOA 支付 EPH（需 approve）
    - **返回值**
      - `bondId (uint256)`：新债券 ID
- **复投**
  - `function getActiveBonds(address user) view returns (uint256[] ids)`
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `ids (uint256[])`：该用户名下 bondId 列表（MVP：直接返回全量）
  - `function canReinvest(uint256 bondId) view returns (bool ok, uint256 reinvestU, uint256 stage)`
    - **入参**
      - `bondId (uint256)`：债券 ID
    - **返回值**
      - `ok (bool)`：是否可复投
      - `reinvestU (uint256)`：本次可复投金额（U，18 位）
      - `stage (uint256)`：当前可决策的阶段（按 10 天一个阶段）
  - `function reinvest(uint256 bondId, bool useInternal)`
    - **入参**
      - `bondId (uint256)`：债券 ID（必须属于当前 EOA）
      - `useInternal (bool)`：同 createBond
  - `function batchReinvestByPackage(uint8 packageId, uint256[] bondIds, bool useInternal) returns (uint256 processed, uint256 totalReinvestU, uint256 totalEphAmount)`
    - **用途**
      - ✅ 一次交易批量复投多笔订单（同一套餐：30天=1 / 60天=2），显著减少钱包弹窗次数
    - **入参**
      - `packageId (uint8)`：仅允许 1/2（30/60 天套餐）
      - `bondIds (uint256[])`：要尝试复投的订单 ID 列表（建议前端先筛选可复投；合约也会自动跳过不可复投/不属于用户/套餐不匹配的单）
      - `useInternal (bool)`：同 createBond
    - **返回值**
      - `processed (uint256)`：实际成功复投的订单数量
      - `totalReinvestU (uint256)`：本次批量复投总金额（U，18 位）
      - `totalEphAmount (uint256)`：若 useInternal=false，对应总消耗 EPH（18 位）
- **提现（建议真实前端做）**
  - `function getClaimable(uint256 bondId) view returns (uint256 principalU, uint256 interestU)`
    - **入参**
      - `bondId (uint256)`
    - **返回值**
      - `principalU (uint256)`：当前可领本金（U，18 位）
      - `interestU (uint256)`：当前可领利息（U，18 位）
  - `function claimPrincipal(uint256 bondId)`
    - **入参**
      - `bondId (uint256)`
  - `function claimInterest(uint256 bondId)`
    - **入参**
      - `bondId (uint256)`
  - `function getCooldownRemaining(address user) view returns (uint256)`
    - **用途**
      - 查询“下单冷却还剩多少秒”（用于前端禁用按钮/显示倒计时）
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `seconds (uint256)`：剩余冷却秒数（0 表示已过冷却或从未下单）

### ✅ 可复制给前端：静态读取“每日可提本金/利息”的调用流程（只读）

目标：前端页面显示“每个订单今天可提多少本金/利息”，以及合计值。

**步骤：**

1) 读用户当前活跃订单列表（bondId 列表）
   - `BondCore.getActiveBonds(userEOA) -> uint256[] ids`

2) 对每个 `bondId` 读取两份数据（并行 Promise.all）
   - 订单静态信息（用于展示基础字段：套餐/下单金额/下单时间/日利率/已领取）
     - `BondCore.bonds(bondId) -> (owner, packageId, principalU, startTime, dailyRateWad, claimedPrincipalU, claimedInterestU)`
   - 今日可提（核心：合约内部已按 10/30/60 分段公式计算，无需前端自己推导）
     - `BondCore.getClaimable(bondId) -> (principalU, interestU)`

3) 如需把 U 换算成 EPH 显示（可选）
   - `PriceOracle.getEPHAmountForU(principalU)`
   - `PriceOracle.getEPHAmountForU(interestU)`

**备注：**
- “每日全部可提”的效果，就是 `getClaimable` 每天返回增加的额度；前端不需要做任何“按天推公式”。
- 倒计时/进度条：使用链上时间 `latestBlock.timestamp` 做当前时间来源。

### ✅ 可复制给前端：提现交易流程（用户操作）

- 提本金：`BondCore.claimPrincipal(bondId)`
- 提利息：`BondCore.claimInterest(bondId)`
- ✅（按产品图）一键领取（该用户所有订单“本金+利息”合计，**1次钱包确认**）：`BondCore.claimAll()`
- （可选保留）一键提本金：`BondCore.claimAllPrincipal()`
- （可选保留）一键提利息：`BondCore.claimAllInterest()`

> 兑付资金会从 `InteractionContract` 转到用户的 `UserWallet`（不是直接转到 EOA）。

### ✅ 可复制给前端：`/earnings`（债券收益验收页）——“一页汇总静态 + 动态”的读取/交易流程

用途：

- 页面上半：**债券收益（静态：手动领取）**（本金/利息用 EPH 兑付到 UserWallet）
- 页面下半：**动态收益（自动发放到 UserWallet）**（LCV 进 UserWallet；推广/小区为 7 天线性释放）

#### 1) 计算 day（必须用链上时间）

1) 读链上时间戳（不要用本地时间）
   - `provider.getBlock("latest").timestamp`
2) 计算：
   - `dayNow = floor(timestamp / 86400)`（UTC 日）
   - `activityDay = max(0, dayNow - 1)`（通常看昨天，T+1）
   - `payoutDay = activityDay + 1`（爆破池使用）

#### 2) 取 UserWallet（动态收益都用 wallet 作为入参）

- `wallet = AccountManager.getWallet(userEOA)`
- ⚠️ 若 `wallet == 0x0`：说明未注册/无钱包
  - 静态债券部分仍可展示（如果你允许未注册下单则另说；本系统一般要求先注册）
  - 动态收益部分建议直接展示 0，并提示“请先注册”

#### 3) 静态债券收益（只读汇总）

1) 读用户债券列表：
   - `bondIds = BondCore.getActiveBonds(userEOA)`
2) 对每个 `bondId` 并行读取：
   - `BondCore.bonds(bondId)`（用于展示：套餐/下单金额/已领取等）
   - `BondCore.getClaimable(bondId) -> (principalU, interestU)`（核心：合约已按 10/30/60 分段公式算好）
3) 汇总显示（单位 U）：
   - **累计投资本金**：所有 `principalU` 求和
   - **当前可领取本金**：所有 `getClaimable.principalU` 求和
   - **当前可领取投资收益**：所有 `getClaimable.interestU` 求和
   - **累计投资收益（已释放利息）**：对每单用 `claimedInterestU + claimableInterestU` 求和

#### 4) 静态领取（两按钮，各 1 次钱包确认）

> ✅ 最新产品图：静态领取只有 1 个按钮（一次交易领取“本金+利息”）。

- **领取（本金+利息）**：`BondCore.claimAll()`（一次交易把“所有订单当前可领本金+可领利息”兑付成 EPH → UserWallet）

#### 5) 动态收益（只读展示：自动发放到 UserWallet）

> 统一约定：动态收益“归属参数”都是 `wallet=UserWallet`，不是 EOA。

##### 5.1 推广收益（ReferralReward：直推/间推，7 天释放）

- 入参：`day=activityDay`，`wallet=UserWallet`
- 读取：
  - 直推总应得：`ReferralReward.pending(day, 2, wallet)`
  - 间推总应得：`ReferralReward.pending(day, 3, wallet)`
  - 已释放到钱包：`ReferralReward.claimedAmount(day, kind, wallet)`
  - 当前可释放：`ReferralReward.claimableNow(day, kind, wallet)`
  - 释放开始时间：`ReferralReward.dayVestingStart(day)`

展示口径建议：

- “累计推广收益” = 直推总应得 + 间推总应得
- “已释放/未释放” = claimedAmount 合计 / (总应得-claimedAmount)

##### 5.2 小区收益（PerformanceReward：团队，7 天释放）

- 入参：`day=activityDay`，`wallet=UserWallet`
- 读取：
  - 总应得：`PerformanceReward.pending(day, wallet)`
  - 已释放：`PerformanceReward.claimedAmount(day, wallet)`
  - 当前可释放：`PerformanceReward.claimableNow(day, wallet)`
  - 释放开始时间：`PerformanceReward.dayVestingStart(day)`

##### 5.3 节点收益（NodeReward：按日分配）

- 入参：`day=activityDay`，`wallet=UserWallet`
- 读取：
  - 小节点：`pending(day, 0, wallet)` + `claimedAmount(day, 0, wallet)`
  - 大节点：`pending(day, 1, wallet)` + `claimedAmount(day, 1, wallet)`

展示口径建议：

- “累计小节点收益” = claimed + pending
- “累计大节点收益” = claimed + pending

##### 5.4 爆破奖池（BombPool：注意 payoutDay）

- 入参：`payoutDay = activityDay + 1`，`wallet=UserWallet`
- 读取：
  - 总应得：`BombPool.entitlementAmount(payoutDay, wallet)`
  - 累计已发放（用于“累计爆破奖池收益”）：`BombPool.claimedAmount(payoutDay, wallet)`
  - 当前可释放：`BombPool.claimableNow(payoutDay, wallet)`

#### 6) 兼容性提醒（非常重要）

如果你在某条链上出现 `execution reverted (no data present)`，通常是：

- **前端 ABI 更新了**，但该链上的 Reward 合约还是旧版本，缺少 `claimedAmount/claimableNow/dayVestingStart` 等新接口。

真实前端建议：

- 对这些“新接口读取”做 try/catch（失败就降级显示 0），避免整个页面因为单个字段就刷新失败。

复投的业务意义（串联到 rewards）：

- `reinvest()` 成功后会把当日的复投金额记到 `InteractionContract.dailyReinvestU[day]`
- 这就是后面 `triggerDailyRedemption(day)` 的资金来源（动态奖励闭环）

复投的“授权/确认”注意事项（前端最关心）：

- `useInternal=false`（用钱包里的 EPH 复投）：
  - 需要 ERC20 授权：`EPHToken.approve(BondCore, allowance)`
  - ✅ 推荐一次性给大额度（甚至 MaxUint256），之后每次复投/批量复投就只需要确认 **1 笔交易**
- `useInternal=true`（✅ 合约钱包未领取余额模型：先转入 UserWallet 再扣）：
  - 不需要 ERC20 approve（因为不走 EPH transferFrom）
  - **需要用户授权一次**：`UserWallet.setAuthorizedSystemContract(BondCore, true)`（否则报 `UserWallet: not authorized`）
  - 扣款来源（前端展示口径）：`BondCore.getInternalBalanceU(user)` 的 `totalU`（=当前可领取本金+可领取利息）
  - 支付过程（合约内部自动做，无需额外按钮）：
    - BondCore 先把“当前可领取本金/利息(U)”**自动转入** UserWallet 的内部余额（新增：内部本金U + 内部利息U）
    - 然后从 UserWallet 扣款：**先扣本金，不够再扣利息**（`UserWallet.deductInternalU(amountU)`）

---

### ✅ 可复制给前端：复投（单笔/一键，EOA/合约钱包）调用流程（最新）

> 复投只适用于 30/60 天套餐（packageId=1/2），且每 10 天一个阶段；前端务必先用 `canReinvest` 做“可点性判断”。

#### A) 单笔复投（EOA 钱包支付：useInternal=false）

1) `BondCore.canReinvest(bondId) -> (ok, reinvestU, stage)`
   - `ok=false`：提示“未到 10 天游标/最后阶段/已复投过”等，直接 return
2) `PriceOracle.getEPHAmountForU(reinvestU) -> ephNeeded`
3) `EPHToken.allowance(userEOA, BondCore)` 不足则先 `EPHToken.approve(BondCore, MaxUint256 或 >=ephNeeded)`（1 笔交易）
4) `BondCore.reinvest(bondId, false)`（1 笔交易）

#### B) 单笔复投（合约钱包未领取余额：useInternal=true）

0) （只需第一次）`UserWallet.setAuthorizedSystemContract(BondCore, true)`
1) `BondCore.canReinvest(bondId) -> (ok, reinvestU, stage)`
2) （展示用）`BondCore.getInternalBalanceU(userEOA) -> totalU`（可用于合约钱包复投的未领取余额）
3) `BondCore.reinvest(bondId, true)`（1 笔交易）

> 合约内部会自动把“当前可领取本金/利息(U)”转入 UserWallet 内部余额，再扣款（先本金后利息），前端无需额外按钮。

#### C) 一键复投（按套餐分组，一次最多 2 笔复投交易）

通用读取：
- `bondIds = BondCore.getActiveBonds(userEOA)`
- 遍历 `bondIds`：
  - 读取 `BondCore.bonds(bondId).packageId`，只保留 `1/2`
  - `canReinvest(bondId)` 过滤出可复投订单
  - 分组：`idsPkg1(30天)` / `idsPkg2(60天)`

EOA 钱包支付（useInternal=false）：
- （可选优化）按 `reinvestU` 汇总成 `sumU1/sumU2`，一次性 approve（推荐 MaxUint256）
- `BondCore.batchReinvestByPackage(1, idsPkg1, false)`
- `BondCore.batchReinvestByPackage(2, idsPkg2, false)`

合约钱包未领取余额（useInternal=true）：
- （只需第一次）`UserWallet.setAuthorizedSystemContract(BondCore, true)`
- `BondCore.batchReinvestByPackage(1, idsPkg1, true)`
- `BondCore.batchReinvestByPackage(2, idsPkg2, true)`

---

### ✅ 可复制给前端：推广锁仓页（/referral-lock）& 小区锁仓页（/team-lock）读取流程（累计口径）

> 重要：如果 UI 显示的是“累计推广收益/累计小区收益（已释放/未释放）”，不要只读 `activityDay(dayNow-1)`，需要用“锁仓订单列表分页接口”跨天累计。

#### 1) 推广锁仓（ReferralReward：直推/间推）

0) `userWallet = AccountManager.getWallet(userEOA)`
1) 分别按 kind 拿 day 列表（分页）：
   - 直推：`ReferralReward.walletDayCount(2, userWallet)` / `getWalletDays(2, userWallet, offset, limit)`
   - 间推：`ReferralReward.walletDayCount(3, userWallet)` / `getWalletDays(3, userWallet, offset, limit)`
2) 对每个 day 调：
   - `ReferralReward.getLockOrder(day, kind, userWallet) -> (entitlementLCV, claimedLCV, claimableNowLCV, vestingStartTs, priceU)`
3) 前端汇总（建议）：
   - 累计推广收益 = Σ(entitlementLCV)
   - 已释放 = Σ(claimedLCV)
   - 未释放 = Σ(entitlementLCV - claimedLCV)
   - 今日可释放 = Σ(claimableNowLCV)

#### 2) 小区锁仓（PerformanceReward：团队）

0) `userWallet = AccountManager.getWallet(userEOA)`
1) `PerformanceReward.walletDayCount(userWallet)` / `PerformanceReward.getWalletDays(userWallet, offset, limit)`
2) 对每个 day 调：
   - `PerformanceReward.getLockOrder(day, userWallet) -> (entitlementLCV, claimedLCV, claimableNowLCV, vestingStartTs, priceU, dayPoolLCV, dayTotalWeightedU)`
3) 汇总口径同上
4) （可选，用于解释公式/验收）
   - `BondCore.activeTotalU(userEOA)`（个人未到期订单金额）
   - `OnchainRewardsController.smallAreaU(userEOA)`（个人小区业绩）
   - 前端按 V0~V5 规则计算等级加成，展示“个人加成后小区业绩”

✅ **可选优化（你选的 B 方案：减少前端调用次数）**  
合约新增一个聚合 view：`PerformanceReward.getLockOrderExplain(day, userEOA)`，一次性返回：

- `userWallet`：该用户的 UserWallet 地址
- `smallAreaU`：个人小区业绩（U，1e18）
- `bonusBps`：等级加成（bps，例如 11000=1.1x）
- `personalBoostedSmallAreaU`：个人小区加成业绩（U，1e18）
- `dayTotalWeightedU`：全网小区加成业绩（U，1e18）
- `rewardU`：小区收益（USDT 口径，U，1e18；= entitlementLCV * priceU / 1e18）
- 以及该 day 锁仓订单本体：`entitlementLCV/claimedLCV/claimableNowLCV/vestingStartTs/priceU/dayPoolLCV`

> 前端页面红框 3 个值可直接取：
> - 个人小区加成业绩：`personalBoostedSmallAreaU`
> - 全网小区加成业绩：`dayTotalWeightedU`
> - 小区收益（USDT口径）：`rewardU`

---

## 4.4 交互/兑付模块（InteractionContract：兑付 + 代理卖出扣税）

### 4.4.1 `InteractionContract`（key：`InteractionContract`）

用途：

- **T+1 兑付**：把 `dailyReinvestU[day]` 换算为 LCV，并把 LCV 发到 `RewardDistributor`
- **代理卖出扣税**：由 `UserWallet.sellLCV` 间接触发

前端建议暴露的接口：

- **view**
  - `function currentDay() view returns (uint256)`
    - **返回值**
      - `day (uint256)`：当前 day（UTC，`block.timestamp/86400`）
  - `function dailyReinvestU(uint256 day) view returns (uint256)`
    - **入参**
      - `day (uint256)`：目标 day
    - **返回值**
      - `u (uint256)`：该 day 全网复投记账的 U（18 位）
  - `function redeemed(uint256 day) view returns (bool)`
    - **入参**
      - `day (uint256)`
    - **返回值**
      - `done (bool)`：该 day 是否已兑付
- **tx**
  - `function triggerDailyRedemption(uint256 day)`
    - **入参**
      - `day (uint256)`：要兑付的 day（必须满足 T+1，通常填 `currentDay-1`）

前端“兑付按钮”的推荐逻辑：

1) `dayNow = currentDay()`
2) 默认填 `day = dayNow - 1`
3) 先读 `dailyReinvestU(day)`（=0 就提示“这天没复投”）
4) 再点 `triggerDailyRedemption(day)`

---

## 4.5 奖励模块（RD 拆分 + 各模块 compute/claim）

### 4.5.1 `RewardDistributor`（key：`RewardDistributor`）

用途：接收兑付来的 day 奖励总量，并在 `finalizeDay` 时拆桶并 notify 到模块。

- **view**
  - `function owner() view returns (address)`
    - **返回值**
      - `owner (address)`：系统 owner（用于前端判断权限）
  - `function finalized(uint256 day) view returns (bool)`
    - **入参**
      - `day (uint256)`
    - **返回值**
      - `done (bool)`：是否已 finalize
  - `function dayPriceU(uint256 day) view returns (uint256)`
    - **入参**
      - `day (uint256)`
    - **返回值**
      - `priceU (uint256)`：当日 U/LCV（18 位）
- **owner tx**
  - `function finalizeDay(uint256 day)`
    - **入参**
      - `day (uint256)`：目标 day（必须已 `notifyDailyRewards`）

### 4.5.2 `ReferralReward`（key：`ReferralReward`）

- **compute（permissionless / keeper tx）**
  - `function computeDay(uint256 day, uint256 maxUsers)`
    - **入参**
      - `day (uint256)`：目标 day
      - `maxUsers (uint256)`：本次最多处理多少活跃用户（用于分批 compute）
- **view**
  - `function pending(uint256 day, uint8 kind, address wallet) view returns (uint256)`
    - **入参**
      - `day (uint256)`
      - `kind (uint8)`：2=直推，3=间推
      - `wallet (address)`：用户钱包地址
    - **返回值**
      - `entitlementLCV (uint256)`：总应得（18 位）
  - `function claimedAmount(uint256 day, uint8 kind, address wallet) view returns (uint256)`
  - `function claimableNow(uint256 day, uint8 kind, address wallet) view returns (uint256)`
  - `function dayVestingStart(uint256 day) view returns (uint256)`
  - `function dayWalletCount(uint256 day, uint8 kind) view returns (uint256)`
  - `function getDayWallets(uint256 day, uint8 kind, uint256 offset, uint256 limit) view returns (address[] wallets)`
- **自动发放（permissionless / keeper tx）**
  - `function release(uint256 day, uint8 kind, address wallet)`
    - 说明：任何人可调用；把 `claimableNow` 转入 wallet
  - `function releaseDay(uint256 day, uint8 kind, uint256 offset, uint256 limit)`
    - 说明：分页批量释放（按 dayWallets 列表）；单个 wallet 失败不会影响其他 wallet

### 4.5.3 `PerformanceReward`（key：`PerformanceReward`）

团队/业绩：先 computeWeights，再 distributePending，然后用户按 7 天游释放领取。

- **owner tx**
  - `function computeWeights(uint256 day, uint256 maxUsers)`
    - **入参**
      - `day (uint256)`
      - `maxUsers (uint256)`：每次处理用户数（分批计算总权重）
  - `function distributePending(uint256 day, uint256 maxUsers)`
    - **入参**
      - `day (uint256)`
      - `maxUsers (uint256)`：每次处理用户数（分批写入 pending）
- **view**
  - `function pending(uint256 day, address wallet) view returns (uint256)`
    - **入参**
      - `day (uint256)`
      - `wallet (address)`
    - **返回值**
      - `entitlementLCV (uint256)`：总应得（18 位）
  - `function claimableNow(uint256 day, address wallet) view returns (uint256)`
    - **入参**
      - `day (uint256)`
      - `wallet (address)`
    - **返回值**
      - `claimableLCV (uint256)`：当前可领（18 位；未过 24h 通常为 0）
  - `function dayWalletCount(uint256 day) view returns (uint256)`
  - `function getDayWallets(uint256 day, uint256 offset, uint256 limit) view returns (address[] wallets)`
- **自动发放（permissionless / keeper tx）**
  - `function release(uint256 day, address wallet)`
    - 说明：任何人可调用；把 `claimableNow` 转入 wallet
  - `function releaseDay(uint256 day, uint256 offset, uint256 limit)`
    - 说明：分页批量释放（按 dayWallets 列表）；单个 wallet 失败不会影响其他 wallet

### 4.5.4 `BombPool`（key：`BombPool`）

- **重要说明（严格按你图片规则实现）**
  - `RewardDistributor.finalizeDay(activityDay)` 触发 `BombPool.notifyDay(activityDay, ...)`
  - `BombPool` 内部会把这笔奖池记到：`payoutDay = activityDay + 1`（即“发奖日”，用于对齐 14:00 / 18:00 / 24:00 的结算时间窗）
  - 当日奖池只分配 **80%**，剩余 **20%** 自动结转到下一期（结转会在下一期 `notifyDay` 时并入）
  - 80% 的拆分（换算到“总池”）：
    - 14:00：最后 10 笔下单按金额加权，分 **32%**
    - 18:00：最后 10 笔下单按金额加权，分 **32%**
    - 06:00~24:00：按“每 1000U 订单触发的时间片”，分 **16%**；24:00 后把剩余全部给当天第 1 笔 1000U 用户

- **owner tx（结算）**
  - `function settleAt14(uint256 payoutDay)`
  - `function settleAt18(uint256 payoutDay)`
  - `function settleMinute(uint256 payoutDay)`

- **system tx（记录下单）**
  - `function setOrderRecorder(address recorder, bool enabled)`（owner-only；建议部署时把 `BondCore` 加进来）
  - `function recordOrder(address user, uint256 amountU)`（由 `BondCore` 在 `createBond/reinvest` 后自动上报；owner 也可手动调用用于补单/调试）

- **view**
  - `function dayTotalPool(uint256 payoutDay) view returns (uint256)`：当天总池（含结转）
  - `function dayAvailable(uint256 payoutDay) view returns (uint256)`：当天剩余可领（仅 80% 可分配部分）
  - `function carryInLCV(uint256 day) view returns (uint256)`：某天结转进来的数量
  - `function entitlementAmount(uint256 payoutDay, address wallet) view returns (uint256)`：该钱包总应得
  - `function claimableNow(uint256 payoutDay, address wallet) view returns (uint256)`：当前可领（= entitlement - claimed；受 dayAvailable 限制）

- **user tx**
  - `function claim(uint256 payoutDay, address wallet)`
    - **入参**
      - `payoutDay (uint256)`：发奖日（= activityDay+1）
      - `wallet (address)`：会校验 `msg.sender==wallet.user()`

#### ✅ 可直接给前端同事：BombPool（爆破奖池）完整前端调用流程

> 一句话总结：**看“昨天的活动日 activityDay”产生的爆破池份额，会在“今天 payoutDay=activityDay+1”按 14:00 / 18:00 / 24:00 三段规则分配；前端查询与领取都用 payoutDay。**

##### A) 基础入参（所有页面都先算这几个）

0) `userWallet = AccountManager.getWallet(userEOA)`
1) `dayNow = floor(latestBlock.timestamp / 86400)`（或用 `InteractionContract.currentDay()`）
2) `activityDay = max(0, dayNow - 1)`（T+1：默认看昨天）
3) `payoutDay = activityDay + 1`（爆破池“发奖日”）

> 注意：爆破池查询用 **payoutDay**；Referral/Performance 等查询多用 **activityDay**。

##### B) 页面展示（只读：建议并发请求）

对 `payoutDay`：

1) **池子信息（可选但建议展示）**
   - `BombPool.dayTotalPool(payoutDay)`：当天总池（含结转）
   - `BombPool.dayAvailable(payoutDay)`：当天剩余可领总量（只包含“可分配 80%”那部分）
   - `BombPool.carryInLCV(payoutDay)`：当天从上一期结转进来的数量

2) **用户信息（页面核心）**
   - `entitlementLCV = BombPool.entitlementAmount(payoutDay, userWallet)`：总应得
   - `claimedLCV = BombPool.claimedAmount(payoutDay, userWallet)`：累计已领
   - `claimableNowLCV = BombPool.claimableNow(payoutDay, userWallet)`：当前可领

3) **（可选）用于解释“为什么你今天拿到这些”**
   - `BombPool.getLast10Before14(payoutDay)`：14:00 前最后 10 笔（按 amountU 加权）
   - `BombPool.getLast10Before18(payoutDay)`：18:00 前最后 10 笔
   - `BombPool.getQualOrders(payoutDay)`：06:00~24:00 的 1000U 合格订单序列（按时间片分配）

> 前端列表里每个条目是 `(wallet, amountU, ts)`：wallet 是 UserWallet 地址，amountU 是 18 位 U 金额，ts 是 unix 秒。

##### C) 领取（tx：用户按钮）

1) 按钮可点条件（推荐）：
   - `claimableNowLCV > 0`
2) 发送交易：
   - `BombPool.claim(payoutDay, userWallet)`

> 说明：本实现里 `claim` 等价于 `release`（把可领的 LCV 直接打到 UserWallet），通常用户自己点即可；也可以被 keeper/任意人批量触发（见下面 D）。

##### D) （可选）前端“帮忙推进”按钮（permissionless）

> 如果你们前端要做一个“我点一下帮系统跑起来”的按钮，更推荐调用 `InteractionContract.autoRun(maxOps)`；它会顺带推进 BombPool 的结算与自动发放。

如果只想针对 BombPool：

- **到点后结算（任何人可触发；太早会 revert）**
  - `BombPool.settleAt14(payoutDay)`：>= 14:00 才能结算 14 点段
  - `BombPool.settleAt18(payoutDay)`：>= 18:00
  - `BombPool.settleMinute(payoutDay)`：>= 24:00

- **批量发放到用户钱包（permissionless）**
  1) `n = BombPool.dayWalletCount(payoutDay)`
  2) 分页取：`wallets = BombPool.getDayWallets(payoutDay, offset, limit)`
  3) 直接批量发：`BombPool.releaseDay(payoutDay, offset, limit)`（内部会 try/catch 单个失败不影响其它）

#### ✅ 可直接给前端：爆破池页面（14:00/18:00/下单奖池）取值接口清单（仅最后10笔）

> 你前端的 3 个 Tab：**14:00 奖池 / 18:00 奖池 / 下单奖池**，统一只展示“最后 10 笔”。  
> 重要：爆破池所有查询都用 `payoutDay`（发奖日）。

##### 0) 通用（3 个页面共用）

- **基础 day（前端算）**
  - `payoutDay = floor(latestBlock.timestamp / 86400)`
  - `prevPayoutDay = payoutDay - 1`
- **钱包**
  - `userWallet = AccountManager.getWallet(userEOA)`
- **奖池/价格（用于显示 USDT 口径）**
  - `BombPool.dayTotalPool(payoutDay)`：当天总池（LCV，含结转）
  - `BombPool.dayTotalPool(prevPayoutDay)`：上期总池
  - `BombPool.dayPriceU(payoutDay)`：当天价格（U/LCV，1e18）
  - `BombPool.dayPriceU(prevPayoutDay)`：上期价格
- **换算公式（前端）**
  - `amountU = amountLCV * priceU / 1e18`

##### 1) 14:00 奖池页（最后10笔）

- **当前/上期奖池金额（LCV）**（前端用总池 * 比例即可，不需要新接口）
  - `seg14PoolLCV = BombPool.dayTotalPool(day) * 3200 / 10000`（32%）
- **结算状态 + 倒计时（前端算）**
  - ✅ 建议统一用：`BombPool.getSettlementStatus(payoutDay) -> (dayNotified, isSettled14, isSettled18, isSettledMinute, allSettled)`
  - 倒计时仅在 **dayNotified=true 且 isSettled14=false 且 latestTs < payoutDay*86400 + 14*3600** 时才展示：
    - `countdown = max(0, payoutDay*86400 + 14*3600 - latestTs)`
  - 若 `latestTs >= targetTs` 但 `isSettled14=false`：建议展示“待结算”（而不是继续倒计时）
- **列表（最后10笔）**
  - ✅ `BombPool.getLast10Before14(payoutDay) -> (wallet, amountU, ts)[]`
- **“奖金/上期中奖地址/我的奖金”（若要展示，建议合约新增 view）**
  - `BombPool.getLast10Before14WithPrize(payoutDay) -> (wallet, amountU, ts, prizeLCV)[]`
  - `BombPool.getSeg14Winner(payoutDay) -> (wallet, prizeLCV)`
    - winner 口径建议：**最后一笔（last10 的最后一个）**

##### 2) 18:00 奖池页（最后10笔）

- **当前/上期奖池金额（LCV）**
  - `seg18PoolLCV = BombPool.dayTotalPool(day) * 3200 / 10000`（32%）
- **结算状态 + 倒计时（前端算）**
  - ✅ 建议统一用：`BombPool.getSettlementStatus(payoutDay)`（同上）
  - 倒计时仅在 **dayNotified=true 且 isSettled18=false 且 latestTs < payoutDay*86400 + 18*3600** 时才展示：
    - `countdown = max(0, payoutDay*86400 + 18*3600 - latestTs)`
  - 若 `latestTs >= targetTs` 但 `isSettled18=false`：建议展示“待结算”
- **列表（最后10笔）**
  - ✅ `BombPool.getLast10Before18(payoutDay) -> (wallet, amountU, ts)[]`
- **“奖金/上期中奖地址/我的奖金”（若要展示，建议合约新增 view）**
  - `BombPool.getLast10Before18WithPrize(payoutDay) -> (wallet, amountU, ts, prizeLCV)[]`
  - `BombPool.getSeg18Winner(payoutDay) -> (wallet, prizeLCV)`
    - winner 口径建议：**最后一笔（last10 的最后一个）**

##### 3) 下单奖池页（最后10笔）

- **当前奖池金额（LCV）**
  - `segMinutePoolLCV = BombPool.dayTotalPool(day) * 1600 / 10000`（16%）
- **每分钟（展示用，前端平均值）**
  - `perMinuteLCV = segMinutePoolLCV / (18*60)`（06:00~24:00 共 1080 分钟）
- **结算状态 + 倒计时（前端算）**
  - ✅ 建议统一用：`BombPool.getSettlementStatus(payoutDay)`（同上）
  - 24:00 段倒计时仅在 **dayNotified=true 且 isSettledMinute=false 且 latestTs < payoutDay*86400 + 24*3600** 时才展示：
    - `countdown = max(0, payoutDay*86400 + 24*3600 - latestTs)`
  - 若 `latestTs >= targetTs` 但 `isSettledMinute=false`：建议展示“待结算”
- **列表（最后10笔）**
  - 建议新增（否则 `getQualOrders` 可能很长，前端要自己截取末尾 10 条）：
    - `BombPool.getLast10QualOrders(payoutDay) -> (wallet, amountU, ts)[]`
- **“奖金/上期中奖地址/我的奖金”（若要展示，建议合约新增 view）**
  - `BombPool.getLast10QualOrdersWithPrize(payoutDay) -> (wallet, amountU, ts, prizeLCV)[]`
  - `BombPool.getSegMinuteWinner(payoutDay) -> (wallet, prizeLCV)`
    - winner 口径建议：**第 1 笔合格单（qualOrders[0]）**（因为 24:00 后剩余会全部给它）

#### ✅ 可直接给前端：爆破池 3 个页面“实际调用顺序”（可照抄）

> 目标：让前端按固定顺序取值，不会把 `day/activityDay/payoutDay` 搞混，也不会在“未结算”时误显示奖金。

##### Step 0：统一算日与时间（前端本地算）

- `nowTs = latestBlock.timestamp`（秒）
- `payoutDay = floor(nowTs / 86400)`（爆破池“发奖日”）
- `prevPayoutDay = payoutDay - 1`（上期）

##### Step 1：通用并发请求（用于页面顶部“奖池金额/上期奖池金额/换算”）

对 `payoutDay / prevPayoutDay` 并发：

- `priceU = BombPool.dayPriceU(payoutDay)`（U/LCV）
- `priceU_prev = BombPool.dayPriceU(prevPayoutDay)`
- `totalPoolLCV = BombPool.dayTotalPool(payoutDay)`
- `totalPoolLCV_prev = BombPool.dayTotalPool(prevPayoutDay)`
- `settled14/settled18/settledMinute`（用于控制“奖金列/中奖地址”的展示）

前端展示时的换算：

- 14:00 段池子：`seg14PoolLCV = totalPoolLCV * 3200 / 10000`（32%）
- 18:00 段池子：`seg18PoolLCV = totalPoolLCV * 3200 / 10000`（32%）
- 分钟段池子：`segMinutePoolLCV = totalPoolLCV * 1600 / 10000`（16%）
- USDT 口径：`segU = segLCV * priceU / 1e18`

##### Step 2：Tab=14:00 奖池（最后10笔）

1) 倒计时（前端算）：
   - `countdown14 = max(0, payoutDay*86400 + 14*3600 - nowTs)`
2) 列表（建议优先用带奖金的接口；未结算时 prize=0）：
   - `rows = BombPool.getLast10Before14WithPrize(payoutDay)`  
     返回每行：`(wallet, amountU, ts, prizeLCV)`
3) 上期中奖地址（如果你 UI 要显示“上期中奖地址”）：
   - `winnerPrev = BombPool.getSeg14Winner(prevPayoutDay) -> (wallet, prizeLCV)`

展示规则建议：

- 若 `settled14(payoutDay) == false`：本期“奖金列”显示 0（或隐藏），仅展示 last10 的地址/下单金额/时间。
- 若 `settled14(prevPayoutDay) == false`：上期 winner 显示 “-”。

##### Step 3：Tab=18:00 奖池（最后10笔）

1) 倒计时：
   - `countdown18 = max(0, payoutDay*86400 + 18*3600 - nowTs)`
2) 列表：
   - `rows = BombPool.getLast10Before18WithPrize(payoutDay)`
3) 上期中奖地址：
   - `winnerPrev = BombPool.getSeg18Winner(prevPayoutDay)`

##### Step 4：Tab=下单奖池（最后10笔）

> 这里的“下单奖池”是分钟段（06:00~24:00），你 UI 只取最后10笔。

1) “每分钟”展示值（前端平均值）：
   - `perMinuteLCV = segMinutePoolLCV / (18*60)`（06:00~24:00 共 1080 分钟）
2) 今日/昨日切换：
   - 今日：`rows = BombPool.getLast10QualOrdersWithPrize(payoutDay)`
   - 昨日：`rows = BombPool.getLast10QualOrdersWithPrize(prevPayoutDay)`
3) 上期中奖地址：
   - `winnerPrev = BombPool.getSegMinuteWinner(prevPayoutDay)`

##### Step 5：我的排名/金额/奖金（前端从 last10 里直接算）

> ✅ 新增接口后，推荐统一走合约 `BombPool.getUserReverseOrderInfo`：  
> 好处：**即使用户不在最后10笔里，也能拿到“我的倒数下单金额/我的倒数排名”**（按该段全量订单口径）。

接口：

- `BombPool.getUserReverseOrderInfo(payoutDay, userEOA, segment)`
  - segment 取值：`BombPool.SEGMENT_14()` / `BombPool.SEGMENT_18()` / `BombPool.SEGMENT_MINUTE()`
  - 返回：
    - `hasOrder`：我当天该段是否下过单
    - `lastAmountU`：我当天该段“最后一笔”下单金额（U, 1e18）
    - `reverseRankAll`：我当天该段“全量订单倒数排名”（最后一笔=1；没下单=0）
    - `inLast10 / reverseRankInLast10 / amountUInLast10`：如果你 UI 仍然想按“最后10笔榜单”显示，也可以直接用这三个字段

前端展示建议（红框两项）：

- **倒数下单金额**：优先用 `lastAmountU`（未下单为 0）
- **倒数排名**：优先用 `reverseRankAll`（未下单为 0）
- 如果你强制要“榜单口径”，那就用 `reverseRankInLast10 / amountUInLast10`（不在榜单就 0）




### 4.5.5 `NodeReward`（key：`NodeReward`，B2 动态节点奖）

- **owner tx**
  - `function computeDay(uint256 day, uint256 maxHolders)`
    - **入参**
      - `day (uint256)`
      - `maxHolders (uint256)`：每次处理 holder 数量（分批 compute）
- **view**
  - `function pending(uint256 day, uint8 kind, address wallet) view returns (uint256)`
    - **入参**
      - `day (uint256)`
      - `kind (uint8)`：0=小节点，1=大节点
      - `wallet (address)`
    - **返回值**
      - `pendingLCV (uint256)`：待领取（18 位）
- **user tx**
  - `function claim(uint256 day, uint8 kind, address wallet)`
    - **入参**
      - `day (uint256)`
      - `kind (uint8)`：0/1
      - `wallet (address)`：会校验 `msg.sender==wallet.user()`

---

## 4.6 节点模块（买节点入口 + 节点税奖励 + 动态节点奖）

### 4.6.1 `BuyNode` / `ThreeBuyNode`（keys：看你的部署 JSON 是否输出；若无需要补部署输出）

用途：用户用 USDT 买节点，然后调用 `NodeManager.recordPurchase` 记录份额。

- **view**：`getNodePrice()`
- **user tx**：`buyNode(nodeType, amount)`
  - nodeType：1=小节点，2=大节点
  - 前置：USDT `approve` 给 BuyNode/ThreeBuyNode

### 4.6.2 `NodeManager`（同上：需在部署 JSON 有地址）

用途：记录节点份额 + 累积“节点税/盈利税”奖励，并允许用户领取。

- **view**
  - `function userNodes(address user) view returns (uint256 smallShares, uint256 bigShares)`
    - **入参**
      - `user (address)`：用户 EOA
    - **返回值**
      - `smallShares (uint256)`：小节点份数
      - `bigShares (uint256)`：大节点份数
  - `function pendingRewards(address user) view returns (uint256)`
    - **入参**
      - `user (address)`
    - **返回值**
      - `pendingLCV (uint256)`：节点税/盈利税累计待领 LCV（18 位）
- **user tx**
  - `function claimRewards()`
    - **入参**：无
    - **返回值**：无
    - **效果**：把 `pendingRewards[msg.sender]` 的 LCV 转到自己的 UserWallet

与 LCV 的关系（很关键）：

- LCV 可以配置 `setNodeManager(nm)`，让节点税直接进 NodeManager
- 也可以配置 `setAutoDistributeNodeTax(true)`，在买/卖时自动回调 `NodeManager.distributeRewards(...)`

---

## 4.7 流动性兜底模块（LiquidityManager：兑付兜底）

用途：`triggerDailyRedemption` 时如果 LCV 不足，会尝试撤 LP 补足（通常是系统兜底，不给普通用户）。

前端通常只做监控展示（管理后台）：

- `function slippageBps() view returns (uint256)`
  - **返回值**
    - `bps (uint256)`：滑点 bps（默认 300=3%）
- `function setSlippageBps(uint256 bps)`（owner-only）
  - **入参**
    - `bps (uint256)`：0~2000（最大 20%）

（给系统联调/监控用，普通前端一般不直接调用）：

- `function withdrawLCVForRewards(uint256 amountNeeded) returns (uint256 lcvProvided, uint256 ephToTreasury)`
  - **入参**
    - `amountNeeded (uint256)`：IC 还缺多少 LCV（18 位）
  - **返回值**
    - `lcvProvided (uint256)`：实际提供的 LCV（可能小于需要）
    - `ephToTreasury (uint256)`：本次转入国库的 EPH 数量（最小版实现是“把 LM 持有的 EPH 全转国库”）

---

## 5) “把模块串起来”：真实前端应该怎么按顺序调用（最重要）

### 5.1 用户侧（user）

1) **注册**
   - `AccountManager.register(referrer)`
   - `wallet = AccountManager.getWallet(user)`
2) **下单**
   - `BondCore.createBond(...)`
3) **复投（产生 dailyReinvestU）**
   - `BondCore.canReinvest(bondId)` 返回 true 才允许点
   - `BondCore.reinvest(bondId, ...)`
4) **领取（owner 做完拆分+compute 后）**
   - `ReferralReward.claim(day, 2/3, wallet)`
   - `BombPool.claim(payoutDay, wallet)`（注意：`payoutDay = day + 1`）
   - `PerformanceReward.claim(day, wallet)`（注意 24h 解锁 1/7）
   - `NodeReward.claim(day, kind, wallet)`（如启用）

### 5.2 任意人可触发（兑付）

1) `dayNow = InteractionContract.currentDay()`
2) 兑付昨天：`InteractionContract.triggerDailyRedemption(dayNow-1)`

---

## 5.A ✅ 方案A（推荐）：无 keeper 的“懒结算/自动触发”（permissionless）

目标：

- 动态收益不是“下单/复投立刻到账”，而是 **T+1**：第二天有人触发后才会完成“兑付→拆分→计算→自动发放”。
- 不需要常驻 keeper 服务；只要链上出现任意交易触发（下单/复投/静态领取/卖出等），系统就会顺带推进昨天的结算进度。

核心实现：

- `InteractionContract.autoRun(maxOps)` / `autoRunForDay(day, maxOps)`：permissionless 入口
  - 内部用 `try/catch` 逐步推进：
    1) `triggerDailyRedemption(day)`
    2) `RewardDistributor.finalizeDay(day)`
    3) `ReferralReward.computeDay(day, ...)`
    4) `PerformanceReward.computeWeights(day, ...)` + `distributePending(day, ...)`
    5) `NodeReward.computeDay(day, ...)`（如启用）
    6) `BombPool.settleAt14/18/settleMinute(payoutDay)`（如启用/到点）
    7) `releaseDay(...)`（最近 N 天，分页推进；资金最终进入 UserWallet）
- 为避免单笔交易 gas 过高：
  - `maxOps` 控制每次最多推进多少个步骤
  - compute/release 都采用“分页 + 游标”（多次触发逐步完成）

触发源（示例）：

- `BondCore.createBond / reinvest / claimAllPrincipal / claimAllInterest` 会在末尾 `try InteractionContract.autoRun(3)`（失败不影响主业务）
- `InteractionContract.executeSellForWallet`（卖出）会在末尾 self-call `autoRun(3)`（失败不影响卖出）

前端建议：

- 普通用户不需要“领取动态收益”按钮（动态收益自动发到 UserWallet）。
- 可以提供一个“手动触发结算（可选）”按钮（permissionless），调用：
  - `InteractionContract.autoRun(maxOps)`（默认处理昨天 dayNow-1）

---

## 5.B ✅ 可直接发给前端：静态领取 vs 动态领取（A方案，最新调用流程）

### 5.B.1 静态领取（手动领取：本金+利息 → EPH 到 UserWallet）

**读取（只读）**

1) `wallet = AccountManager.getWallet(userEOA)`
2) `bondIds = BondCore.getActiveBonds(userEOA)`
3) 对每个 `bondId`：
   - `BondCore.getClaimable(bondId) -> (principalU, interestU)`
4) 合计展示：
   - `claimablePrincipalU = sum(principalU)`
   - `claimableInterestU = sum(interestU)`

**交易（tx）**

- 单按钮（按产品图）：`BondCore.claimAll()`
  - 效果：把该用户所有订单当前可领的 **本金U+利息U** 汇总 → 按 Oracle 换算成 EPH → 兑付到 `UserWallet`

> 备注：合约内部已顺带 `try InteractionContract.autoRun(3)`，所以用户点“领取”也会推进昨天的动态结算。

### 5.B.2 动态领取（自动发放：LCV 到 UserWallet，T+1 懒结算）

**核心规则**

- 动态收益不是“复投立刻到账”，而是 **T+1**：
  - 当天复投只会累计到 `InteractionContract.dailyReinvestU[day]`
  - 第二天（满足 T+1）后，任意人触发一次 `autoRun()` / 任意业务交易顺带触发，就会推进：
    - `triggerDailyRedemption(day)` → `finalizeDay(day)` → compute → release

**展示（只读）**

1) `wallet = AccountManager.getWallet(userEOA)`
2) `dayNow = floor(latestBlock.timestamp/86400)`
3) `activityDay = max(0, dayNow-1)`（默认看昨天）
4) 用 `wallet` 读各模块（示例）：
   - 推广：`ReferralReward.pending(activityDay, kind, wallet)` + `claimedAmount` + `claimableNow`
   - 小区：`PerformanceReward.pending(activityDay, wallet)` + `claimedAmount` + `claimableNow`
   - 节点：`NodeReward.pending(activityDay, kind, wallet)` + `claimedAmount`
   - 爆破池：`payoutDay=activityDay+1`，读 `BombPool.entitlementAmount/claimedAmount/claimableNow`

**触发（tx）**

-（可选按钮）任何人可点：`InteractionContract.autoRun(maxOps)`
  - 建议 `maxOps=10`（一次推进更多步骤）
  - 默认处理昨天 `dayNow-1`

> 更推荐的触发方式（无需按钮）：下单/复投/静态领取/卖出等入口都已顺带触发 `autoRun(3)`。

### 5.3 管理员侧（owner）

对同一个 day（通常就是 `dayNow-1`）：

1) `RewardDistributor.finalizeDay(day)`
2) `ReferralReward.computeDay(day, maxUsers)`
3) `PerformanceReward.computeWeights(day, maxUsers)`
4) `PerformanceReward.distributePending(day, maxUsers)`
5) `NodeReward.computeDay(day, maxHolders)`（如启用）
6) BombPool 结算（对 `payoutDay = day + 1`）：
   - `BombPool.settleAt14(payoutDay)` 
   - `BombPool.settleAt18(payoutDay)`
   - `BombPool.settleMinute(payoutDay)`

---

## 6) 前端要做的“可点性判断”（避免用户乱点报错）

- **是否 owner**
  - `RewardDistributor.owner() == currentAccount`
- **是否到 T+1**
  - `dayNow = InteractionContract.currentDay()`，兑付 day 只能填 `dayNow-1`
- **当天是否有复投**
  - `InteractionContract.dailyReinvestU(day) > 0`
- **是否已兑付/已拆分**
  - `InteractionContract.redeemed(day)` / `RewardDistributor.finalized(day)`
- **复投按钮是否可点**
  - `BondCore.canReinvest(bondId).ok == true`
- **领取按钮是否可点**
  - `pending(...) > 0` 或 `claimableNow(...) > 0`

---

## 7) 常见报错（前端直接按关键词翻译）

- `IC: already redeemed`：这天已经兑付过了
- `IC: too early`：没到 T+1
- `IC: no reinvest U`：这天没有复投
- `RR: nothing`：没跑 compute 或 day 选错（pending=0）
- `PR: nothing`：未过 24h（claimableNow=0）
- `unknown custom error 0x118cdaa7`：不是 owner（权限错误）


