# 前端可调 API 接口文档（Anvil 本地链）

> 适用范围：你当前这套 **Bond + B2 On-chain Rewards** 合约，在 **本地 Anvil** 上联调。  
> 目标读者：真正要写业务前端（React/Next/Vue 均可）的同学。  
> 本文把“合约接口 = 前端 API”当作标准接口文档：包含 **地址来源、权限、参数、调用顺序、常见 revert**。

---

## 1) 可调配置（必须先对齐）

### 1.1 链参数（Anvil）

- **RPC_URL**：默认 `http://127.0.0.1:8558`
- **CHAIN_ID**：建议 `31337`（避免与 BSC Testnet 的 `97` 冲突）

如果你要让别人也能连你的 Anvil（局域网/公网），必须把 RPC 暴露出来：

```bash
anvil --host 0.0.0.0 --port 8558 --chain-id 31337
```

并开放端口（防火墙/路由器）。

### 1.2 部署地址来源（强约定）

本工程的部署脚本会把地址写到两个 JSON（这就是前端的“地址簿”）：

- `testdata/deploy_local_deps.json`：外部依赖（Token/Oracle/Pair/Router）
- `testdata/deploy_full_bond_b2.json`：核心业务合约（AM/BC/IC/RD/各 Reward 模块）

示例（实际以你本地文件为准）：

- `testdata/deploy_local_deps.json`
  - `EPH_TOKEN`
  - `LCV_TOKEN`
  - `PRICE_ORACLE`
  - `LCV_EPH_PAIR`
  - `PANCAKE_V2_ROUTER`
- `testdata/deploy_full_bond_b2.json`
  - `AccountManager`
  - `BondCore`
  - `InteractionContract`
  - `RewardDistributor`
  - `ReferralReward`
  - `PerformanceReward`
  - `BombPool`
  - `NodeReward`（若部署了）
  - `OnchainRewardsController`
  - `UserWalletFactory` / `UserWalletImpl`

> 前端建议做法：**加载并 merge 两份 JSON**，再按 key 取地址。

### 1.3 前端（Vite）环境变量（可选但推荐）

在前端 `.env.local`：

```ini
VITE_RPC_URL=http://127.0.0.1:8558
VITE_CHAIN_ID=31337

# 可选：把部署 JSON 放到某个静态地址，前端直接 URL 拉取
# VITE_DEPLOYMENT_JSON_URL=http://xxx/deployments.json
```

---

## 2) 重要角色/权限模型（前端必须理解）

### 2.1 user / wallet 的关系

- **user**：EOA（MetaMask 账户）
- **wallet**：UserWallet 合约地址（每个 user 一个）

前端必须先通过 `AccountManager.getWallet(user)` 拿到 wallet，然后所有 “claim/sell/记账” 都围绕 wallet 进行。

### 2.2 owner-only（管理员）函数

下列函数只能由 **部署时的 owner（通常是 Anvil 第 1 个账号 0xf39...）** 调用：

- `RewardDistributor.finalizeDay(day)`
- `ReferralReward.computeDay(day, maxUsers)`
- `PerformanceReward.computeWeights(day, maxUsers)`
- `PerformanceReward.distributePending(day, maxUsers)`
- `BombPool.computeDay(day, maxUsers)`
- `NodeReward.computeDay(day, maxHolders)`

**前端必须在 UI 上明确提示“需 owner 账号”**。  
OZ v5 的常见权限回退是自定义错误 `OwnableUnauthorizedAccount(address)`（很多工具会显示为 `unknown custom error 0x118cdaa7`）。

### 2.3 wallet.user() 校验（用户领取/卖出）

多数“用户动作”会校验：

- `msg.sender == UserWallet(wallet).user()`

因此：**领取按钮必须让用户用自己的 EOA 发送交易**，且传入自己的 wallet 地址。

---

## 3) Day 的定义与 T+1 规则（必须按天对齐）

### 3.1 currentDay()

在本系统里，day 是：

\[
day = \lfloor block.timestamp / 86400 \rfloor
\]

`InteractionContract.currentDay()` 会直接返回这个值。

### 3.2 兑付（triggerDailyRedemption）是 T+1

兑付规则是：

- 只能兑付 **昨天的 day**（T+1）
- 合约条件：`block.timestamp >= (day + 1) * 1 days`

常见回退：

- `IC: too early`：你在 day 当天就兑付当天
- `IC: no reinvest U`：当天 `dailyReinvestU[day] == 0`
- `IC: already redeemed`：该 day 已经兑付过

---

## 4) 合约接口清单（给真正前端用）

> 说明：下面的函数签名以“前端实际需要的业务接口”为主。  
> 你们当前测试台的最小 ABI 参考：`lcv-frontend/src/lib/abis.ts`

### 4.1 AccountManager（注册/推荐/钱包）

地址 key：`AccountManager`

- `register(address referrer) returns (address wallet)`
  - **权限**：任何 user
  - **参数**：`referrer` 可以是 `0x0`（无推荐人）；否则必须已注册
  - **常见 revert**
    - `AM: already registered`
    - `AM: referrer not registered`
    - `AM: self ref`
- `isRegistered(address user) view returns (bool)`
- `getWallet(address user) view returns (address wallet)`
- `getReferrer(address user) view returns (address referrer)`
- `totalUsers() view returns (uint256)`

### 4.2 UserWallet（资产/卖出/均价）

地址获取：`wallet = AccountManager.getWallet(user)`

常用 view：

- `user() view returns (address)`
- `internalInterestU() view returns (uint256)`
- `otherSourceLCVBalance() view returns (uint256)`
- `dappSourceLCVBalance() view returns (uint256)`
- `dappSourceTotalCostU() view returns (uint256)`
- `getDappAvgCostU() view returns (uint256)`
- `balanceOfEPH() view returns (uint256)`
- `balanceOfLCV() view returns (uint256)`

常用 tx：

- `depositOtherLCV(uint256 amount)`
  - **意义**：把“外部来源 LCV（成本按 0）”记入 wallet 的 other 账本
  - **前置**：user 需要先 `LCV.approve(wallet, amount)`
- `sellLCV(uint256 sellAmount)`
  - **意义**：从 wallet 代理卖出 LCV（优先 other，再 dapp），并在 `InteractionContract` 扣 **3% 基础税 + 25% 盈利税**

### 4.3 BondCore（下单/复投）

地址 key：`BondCore`

- `canCreateBond(address user, uint256 amountU) view returns (bool ok, string reason)`
- `createBond(uint8 packageId, uint256 amountU, bool useInternal) returns (uint256 bondId)`
  - **权限**：user
  - **amountU**：单位是 `1e18`（前端输入“整数 U”时需乘 `1e18`）
  - **常见 revert**
    - `BC: not registered`
    - `BC: amount low`（min=300e18）
    - `BC: amount high`（max=1000e18）
    - `BC: cooldown`
    - `BC: below pkg min`
- `getActiveBonds(address user) view returns (uint256[] ids)`
- `reinvest(uint256 bondId, bool useInternal)`
  - **权限**：必须是该 bond 的 owner（否则 `BC: not owner`）
  - **限制**
    - 不能是套餐 0（否则 `BC: no reinvest for pkg0`）
    - 必须满足 `canReinvest(bondId)==true`（否则 `BC: cannot reinvest`）
  - **效果**
    - 记录到 `InteractionContract.dailyReinvestU[day]`（注意：按 bondPoolBps 记账）
    - 同时把本次 reinvest 作为 day activity 记录进 `OnchainRewardsController`（用于推荐/业绩等按天计算）

> 建议真实前端补充 ABI：`canReinvest(uint256) view returns (bool ok, uint256 reinvestU, uint256 stage)`，用于 UI 判断“复投按钮是否可点”。

### 4.4 InteractionContract（兑付）

地址 key：`InteractionContract`

- `currentDay() view returns (uint256)`
- `triggerDailyRedemption(uint256 day)`
  - **权限**：任何账号都能触发（系统设计为“谁触发都行”）
  - **T+1**：只能在 `currentDay >= day + 1` 触发
  - **效果**
    - 把 `dailyReinvestU[day]` 换算成 `requiredLCV`
    - 买 LCV 并转给 `RewardDistributor`
    - 调用 `RewardDistributor.notifyDailyRewards(day, requiredLCV, priceU)`

### 4.5 RewardDistributor（拆分/notify 到模块）

地址 key：`RewardDistributor`

view：

- `owner() view returns (address)`
- `finalized(uint256 day) view returns (bool)`
- `dayPriceU(uint256 day) view returns (uint256)`（U/LCV，1e18）
- `lpReceiver() view returns (address)`
- `dynamicTaxReceiver() view returns (address)`

tx：

- `finalizeDay(uint256 day)`
  - **权限**：owner-only
  - **前置**：当天必须已 `notifyDailyRewards`（即 IC 已兑付转入）
  - **效果**：按比例拆分，并把对应 bucket 转给模块合约并 `notifyDay(...)`

### 4.6 ReferralReward（推荐：直推/间推）

地址 key：`ReferralReward`

- `computeDay(uint256 day, uint256 maxUsers)`（owner-only）
- `pending(uint256 day, uint8 kind, address wallet) view returns (uint256)`
  - kind=2：直推
  - kind=3：间推
- `claim(uint256 day, uint8 kind, address wallet)`（user）
  - 校验：`msg.sender == wallet.user()`
  - 常见 revert：`RR: nothing`（pending 为 0）

### 4.7 PerformanceReward（团队/业绩，7 天游释放）

地址 key：`PerformanceReward`

- `computeWeights(uint256 day, uint256 maxUsers)`（owner-only）
- `distributePending(uint256 day, uint256 maxUsers)`（owner-only）
- `pending(uint256 day, address wallet) view returns (uint256)`（总应得）
- `claimableNow(uint256 day, address wallet) view returns (uint256)`（当前可领）
- `claim(uint256 day, address wallet)`（user）
  - 常见 revert：`PR: nothing`（通常是未过 24h，首笔 1/7 尚未解锁）

### 4.8 BombPool（炸弹池，分段释放）

地址 key：`BombPool`

- `computeDay(uint256 day, uint256 maxUsers)`（owner-only）
- `entitlementAmount(uint256 day, address wallet) view returns (uint256)`（总应得）
- `claimableNow(uint256 day, address wallet, uint256 totalAmountLCV) view returns (uint256)`
- `claim(uint256 day, address wallet)`（user）

### 4.9 NodeReward（动态节点奖，若启用）

地址 key：`NodeReward`

- `computeDay(uint256 day, uint256 maxHolders)`（owner-only）
- `pending(uint256 day, uint8 kind, address wallet) view returns (uint256)`
  - kind=0：小节点
  - kind=1：大节点
- `claim(uint256 day, uint8 kind, address wallet)`（user）

---

## 4.12 EPH / LCV 代币（发币/开关/白名单）

> 你当前工程的真实实现：
>
> - `src/tokens/EPHToken.sol`：一次性铸造 **固定总量** 到管理地址（不可增发）
> - `src/tokens/LCVToken.sol`：一次性铸造到“流动性接收地址 + 交互合约”，并实现 **买/卖开关 + 交易税 + 白名单(免税/可买)**  
>
> 所以“发币”在这套实现里等价于：**从初始持币地址转账给测试账号**（不是 mint）。

### 4.12.1 EPHToken（EPH）

地址 key：`EPH_TOKEN`（来自 `deploy_local_deps.json`）

关键特性：

- 总量固定：`TOTAL_SUPPLY = 1,000,000,000 * 1e18`
- 部署时全部铸造给 `MANAGEMENT`（固定管理地址）
- **无 owner、无 mint**（不可增发）

常用 view：

- `TOTAL_SUPPLY() view returns (uint256)`
- `MANAGEMENT() view returns (address)`
- 标准 ERC20：`balanceOf/transfer/approve/allowance`

“发币/给测试账号打币”（前端/脚本怎么做）：

- 方式 A：用 `MANAGEMENT` 这个账号（持有全部 EPH）直接 `transfer` 给测试账号
- 方式 B：如果你只是想给账号 gas，用 Anvil 的 `anvil_setBalance`（这不是发币，是发 ETH）

### 4.12.2 LCVToken（LCV）

地址 key：`LCV_TOKEN`（来自 `deploy_local_deps.json`）

#### (1) 交易开关（默认只能卖不能买）

LCV 的状态变量：

- `buyEnabled() view returns (bool)`：默认 **false**
- `sellEnabled() view returns (bool)`：默认 **true**

管理员 tx（onlyOwner）：

- `setBuyEnabled(bool enabled)`
  - enabled=true：允许从 pair 买入
  - enabled=false：禁止从 pair 买入（会 revert `LCV: buy not enabled`）
- `setSellEnabled(bool enabled)`
  - enabled=true：允许卖出到 pair
  - enabled=false：禁止卖出到 pair（会 revert `LCV: sell not enabled`）

#### (2) 白名单（管理员可加/可取消；白名单可以购买；白名单“无滑点/无税”）

你合约里实现的白名单机制是 `taxExempt`：

- `taxExempt(address) view returns (bool)`
- `setTaxExempt(address account, bool status)`（onlyOwner）
  - status=true：加入白名单/免税
  - status=false：取消白名单/不免税

**重要口径（避免误解）**：

- 白名单在代码里的效果是：
  - **不收交易税**
  - 并且会 **绕过买入开关检查**（也就是：即便 `buyEnabled=false`，白名单也能从 pair 买入）
- 但 AMM 里的“价格滑点”来自交易对储备与路由成交机制，**Token 合约无法让 AMM 真正 0 滑点**。  
  你们业务里常说的“无滑点”，在当前实现里对应的是 **无税/不扣点**（更准确）。

#### (3) 交易税（买/卖 3%）

在发生 pair 买/卖时（from==pair 或 to==pair），且双方都不在 `taxExempt` 时：

- 买入税：3%
- 卖出税：3%（1.5% 大节点 + 1.5% 小节点；不再包含额外 20% 销毁）

税接收地址：

- `bigNodeTaxReceiver() view returns (address)`
- `smallNodeTaxReceiver() view returns (address)`
- `setTaxReceivers(address big, address small)`（onlyOwner）

可选：节点税进入 NodeManager

- `nodeManager() view returns (address)`
- `setNodeManager(address nm)`（onlyOwner）
  - 设置后，节点税会优先转入 NodeManager（而不是 big/small receiver）
- `autoDistributeNodeTax() view returns (bool)`
- `setAutoDistributeNodeTax(bool enabled)`（onlyOwner）
  - enabled=true 时，LCV 在买/卖扣到节点税后会 `try/catch` 调用 `NodeManager.distributeRewards(big, small)`（失败不会回滚交易）

#### (4) Pair 设置（只能设置一次）

- `pair() view returns (address)`
- `setPair(address pair)`（onlyOwner，且只能设置一次）

#### (5) “发币/给测试账号打 LCV”

LCV 当前实现同样是 **固定总量铸造**（部署时分配）：

- `INITIAL_LIQUIDITY`：2000 万 LCV → `liquidityReceiver`
- `INITIAL_INTERACTION`：100 万 LCV → `interactionContract`

因此“发币”方式是：

- 从 `liquidityReceiver` 或 `interactionContract` 这两个地址 **transfer** 给测试账号

> 你当前 Anvil 部署里 `interactionContract` 地址在 `deploy_full_bond_b2.json`，LCV_TOKEN 在 `deploy_local_deps.json`。
> 建议前端写一个“水龙头（仅本地）”功能：提示用户用 owner/交互合约持币账号给测试账号转一笔 LCV。

---

## 4.10 NodeManager（节点份额 & 节点税分配 & 领取）

> NodeManager 有两条“奖励线”：
>
> 1) **Token 交易税 / 盈利税** 的节点部分（基础 3% + 盈利税 4%/6% 等），会按配置进入 `NodeManager`，由 `NodeManager.distributeRewards(...)` 记账到 `pendingRewards[user]`，用户用 `claimRewards()` 领取到 `UserWallet`。  
> 2) **B2 动态节点奖（NodeReward）**：来自 `RewardDistributor.finalizeDay(day)` 拆分出来的 8%（小 5% + 大 3%），由 `NodeReward.computeDay(day)` 计算后，用户按 day 领取。

地址：

- NodeManager 通常会在部署脚本里写入部署 JSON（若你的 `deploy_full_bond_b2.json` 没有这个 key，需要你把部署脚本输出补上）
- 另外，`InteractionContract` 在卖出时会读取 `LCVToken.nodeManager()`（如果不为 0，则税直接打到 NodeManager）

核心 view（前端展示用）：

- `holdersCount() view returns (uint256)`
- `getHolders(uint256 offset, uint256 limit) view returns (address[] users)`
- `userNodes(address user) view returns (uint256 smallShares, uint256 bigShares)`
- `nodeConfigs(uint8 nodeType) view returns (uint256 maxSupply, uint256 totalSold, uint256 rewardWeight)`
  - nodeType：0=SMALL，1=BIG
- `totalSmallWeight() view returns (uint256)`
- `totalBigWeight() view returns (uint256)`
- `pendingRewards(address user) view returns (uint256)`（节点税/盈利税累计待领）
- `hasNode(address user) view returns (bool)`（用于 UI 显示“是否有节点”）

用户 tx：

- `claimRewards()`
  - **权限**：user
  - **效果**：把 `pendingRewards[msg.sender]` 的 LCV 转到自己的 `UserWallet`
  - **常见 revert**
    - `NM: no rewards`：没有可领的节点税奖励

管理员/系统 tx（通常前端不暴露给普通用户）：

- `distributeRewards(uint256 bigAmount, uint256 smallAmount)`
  - **权限**：若 `taxCaller!=0`，则必须 `msg.sender==taxCaller`
  - **意义**：把“节点税收入”按 holders 份额×权重分配到 `pendingRewards[user]`
  - **注意**：为避免没有 holder 时阻塞上游，它会把金额累积到 carry，不再 revert

---

## 4.11 BuyNode / ThreeBuyNode（节点购买入口）

> 说明：NodeManager 本身不做收款兑换，购买入口在 `BuyNode` / `ThreeBuyNode`。  
> 两者都会在购买成功后调用 `NodeManager.recordPurchase(user, nodeType, shares)` 落库节点份额。

### BuyNode（链上购买）

- `buyNode(uint8 nodeType, uint256 amount)`
  - nodeType：`1=star(小节点)`，`2=galaxy(大节点)`
  - amount：份数
  - **前置**
    - user 已注册（否则 `BN: not registered`）
    - user 需要先 `USDT.approve(BuyNode, totalPrice)`
  - **常见 revert**
    - `VaultIsNull()`：未配置 vaults
    - `ParamError()`：参数非法

### ThreeBuyNode（第三方购买）

- `buyNode(uint8 nodeType, uint256 amount)`（参数同 BuyNode）
  - **差异**：支付后会把 5% 捐给 DeBoxShares，剩余 95% 给 vault
  - **常见 revert**
    - `VaultIsNull()` / `ParamError()` / `TBN: not registered`

---

## 5) 节点闭环（两条路径：节点税 vs NodeReward）

### 5.1 节点税（来自卖出/盈利税）领取闭环

1) 用户先买节点（`BuyNode.buyNode` 或 `ThreeBuyNode.buyNode`）→ NodeManager 记录份额
2) 系统发生卖出/盈利税分配到节点（在 `InteractionContract.executeSellForWallet` 中：如果 `LCVToken.nodeManager()!=0`，节点税直接打到 NodeManager）
3) （若需要）由 `NodeManager.distributeRewards(bigAmount, smallAmount)` 把收到的税分配到 `pendingRewards[user]`
4) 用户 `NodeManager.claimRewards()` 领取到 UserWallet

### 5.2 B2 动态节点奖（NodeReward）闭环

1) `BondCore.reinvest` 产生 day activity（并累计 `dailyReinvestU[day]`）
2) T+1：`InteractionContract.triggerDailyRedemption(day)`
3) owner：`RewardDistributor.finalizeDay(day)`（把 8% 节点桶转给 NodeReward 并 notifyDay）
4) owner：`NodeReward.computeDay(day, maxHolders)`
5) 用户：`NodeReward.claim(day, kind, wallet)` 领取

---

## 5) 业务闭环：前端调用顺序（推荐你们照抄）

### 5.1 用户注册 → 生成钱包

1) `AccountManager.isRegistered(user)`
2) 若未注册：`AccountManager.register(referrer)`
3) `wallet = AccountManager.getWallet(user)`

### 5.2 下单（createBond）

1) `BondCore.canCreateBond(user, amountU)`
2) `BondCore.createBond(packageId, amountU, useInternal)`

### 5.3 复投（reinvest）

> 复投是 **下级用户自己** 点，不是管理员点。

1) `BondCore.getActiveBonds(user)` 找 bondId
2)（建议）`BondCore.canReinvest(bondId)` 判断是否可复投
3) `BondCore.reinvest(bondId, useInternal)`

### 5.4 T+1 兑付（把 day 的复投 U 兑换成 LCV 发到 RD）

1) `dayNow = InteractionContract.currentDay()`
2) 选择 `day = dayNow - 1`
3) `InteractionContract.triggerDailyRedemption(day)`

### 5.5 RD 拆分（owner-only）

1) `RewardDistributor.finalizeDay(day)`

### 5.6 compute（owner-only）

对同一个 `day`：

- `ReferralReward.computeDay(day, maxUsers)`
- `BombPool.computeDay(day, maxUsers)`
- `PerformanceReward.computeWeights(day, maxUsers)`
- `PerformanceReward.distributePending(day, maxUsers)`
- `NodeReward.computeDay(day, maxHolders)`（若启用）

### 5.7 claim（用户领取）

对同一个 `day`：

- 推荐：`ReferralReward.claim(day, 2, wallet)` / `ReferralReward.claim(day, 3, wallet)`
- 炸弹池：`BombPool.claim(day, wallet)`
- 团队：`PerformanceReward.claim(day, wallet)`（注意 7 天游释放；通常要过 24h 才有首笔）
- 节点：`NodeReward.claim(day, kind, wallet)`（若启用）

---

## 6) 常见报错速查（前端必须做友好提示）

### 6.1 兑付相关（IC）

- `IC: already redeemed`：这个 day 已经兑付过了
- `IC: too early`：没到 T+1
- `IC: no reinvest U`：当天没有复投记账（`dailyReinvestU[day]==0`）

### 6.2 拆分/compute 权限

- `unknown custom error 0x118cdaa7`（或类似）  
  基本就是：**你不是 owner**（OZ v5 的 `OwnableUnauthorizedAccount`）

### 6.3 领取 nothing

- `RR: nothing`：该 day 对该 wallet 的 pending 为 0（常见原因：没跑 computeDay / day 选错）
- `PR: nothing`：常见原因是 **未过 24h**，`claimableNow==0`

---

## 7) 前端实现建议（TypeScript + ethers v6）

### 7.1 地址加载（建议）

- 方式 1：把两份 JSON 放到前端 `public/`，启动时 fetch：
  - `/deploy_local_deps.json`
  - `/deploy_full_bond_b2.json`
- 方式 2：后端/运维把合并后的 deployments.json 放到固定 URL，前端用 `VITE_DEPLOYMENT_JSON_URL` 拉取

### 7.2 ABI 管理（建议）

真实业务前端不要依赖“整份 Foundry out/ABI”，建议维护 **最小 ABI**（稳定、可控）。  
你们当前最小 ABI 参考：`lcv-frontend/src/lib/abis.ts`

建议补充：

- `BondCore.canReinvest(uint256)`（用于复投按钮）
- `RewardDistributor.dayAvailable(uint256)`（用于显示当日总量/是否可拆分）
- `InteractionContract.dailyReinvestU(uint256)` / `redeemed(uint256)`（用于显示兑付状态）

---

## 8) 给“真正前端”交付清单（你需要给对方什么）

1) **RPC_URL / CHAIN_ID**（Anvil）
2) **部署地址 JSON**
   - `deploy_local_deps.json`
   - `deploy_full_bond_b2.json`
3) **ABI（最小 ABI 或完整 ABI）**
   - 推荐：最小 ABI（和本文接口一致）
4) **权限说明**
   - 哪些按钮要 owner（finalize/compute）
   - 哪些按钮是用户自己点（claim/reinvest/sell）


