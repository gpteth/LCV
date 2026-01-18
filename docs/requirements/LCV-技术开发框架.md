# LCV 项目合约技术开发框架（完整版）

## 一、项目架构总览

### 1.1 核心模块拆分（当前仓库实现）⭐ 采用 UUPS（ERC1967Proxy）UserWallet 方案

```
LCV-Project/
├─ Token 层（代币合约）
│  ├─ EPHToken.sol          # 标准 ERC20，10亿总量
│  └─ LCVToken.sol          # 带税 ERC20，2100万总量，税收分配给 NodeManager
│
├─ UserWallet 层（用户委托钱包）⭐ 新增
│  ├─ UserWalletFactory.sol # ⭐ Factory：创建 ERC1967Proxy（UUPS），并管理实现合约版本
│  └─ UserWallet.sol        # ⭐ UUPS 实现合约（逻辑合约，initialize）
│
├─ Account 层（账号与推荐关系）
│  └─ AccountManager.sol    # 账号注册时自动创建 UserWallet、推荐关系树
│
├─ Node 层（节点管理）⭐ 新增
│  ├─ NodeManager.sol       # 节点份数管理、税收分配、奖励提取（与 AccountManager 等级联动）
│  ├─ BuyNode.sol           # ⭐ 节点购买入口（USDT + Router），资金分配到 vaults
│  └─ ThreeBuyNode.sol      # ⭐ 第三方购买入口（USDT + Router），95% vaults + 5% DeBoxShares
│
├─ Bond 层（债券核心逻辑）
│  ├─ BondCore.sol          # 订单管理、通过 UserWallet 扣款/发放
│  ├─ BondPackages.sol      # 3种套餐配置、利率增长规则（可独立库）
│  └─ BondRelease.sol       # 每日释放本金/利息的复杂公式（可独立库）
│
├─ Reward 层（动态收益分配）
│  ├─ RewardDistributor.sol # ⭐ 总控：接收日兑付 LCV，拆分比例；可选“委托到模块”
│  ├─ ReferralReward.sol    # ✅ 已实现最小版：推荐奖励（kind 2/3）Merkle root + claim
│  ├─ PerformanceReward.sol # ✅ 已实现最小版：团队/业绩（kind 4）Merkle root + claim
│  └─ BombPool.sol          # ✅ 已实现：炸弹池（kind 5）Merkle + 三段释放（14:00 40% / 18:00 80% / 18-24线性释放20%，UTC）
│
├─ Liquidity 层（流动性管理）
│  └─ LiquidityManager.sol  # ✅ 已实现：支持 Router 撤LP（Pancake v2 Router）+ 应急 LCV；EPH 全部进 Treasury
│
├─ Interaction 层（交互合约：全局资金池）⭐ 大幅简化
│  └─ InteractionContract.sol # 只管理全局 EPH/LCV 池，不再记录用户余额
│
└─ 辅助模块
   ├─ PriceOracle.sol       # 价格查询：从 v2 pair 读取 EPH/LCV 实时价
   ├─ Treasury.sol          # （可选）国库合约：你也可以直接用“固定国库地址（EOA/多签）”，不必部署合约
   └─ AccessControl.sol     # ⚠️ 未实现：当前主要用 Ownable + 白名单/recorder 映射（后续可升级为分级权限）
```

**架构亮点（按当前实现）**：
- ✅ **资金隔离**：每个用户独立 UserWallet，天然隔离 DAPP 来源与其他来源
- ✅ **可升级**：UserWallet 采用 UUPS（ERC1967Proxy），便于后续修复/升级逻辑
- ✅ **清晰权限**：UserWallet owner（建议多签）+ InteractionContract 统一授权“奖励记账模块”
- ✅ **节点分红**：NodeManager 统一管理大/小节点购买与税收分配
- ✅ **简化 LCVToken**：税收直接转给 NodeManager，盈利税委托给 UserWallet

### 1.2 当前落地状态（✅已实现 / ⚠️未实现）

- **Token**：`EPHToken` ✅；`LCVToken` ✅（买/卖税 3% + NodeManager 集成）
- **UserWallet**：`UserWallet` ✅（UUPS）；`UserWalletFactory` ✅（创建 ERC1967Proxy）
- **Account**：`AccountManager` ✅
- **Node**：`NodeManager` ✅；`BuyNode/ThreeBuyNode` ✅（USDT 支付、按规则分账）
- **Bond**：`BondCore/BondPackages/BondRelease` ✅（含 Step1~Step3 集成测试）
- **Interaction**：`InteractionContract` ✅（代理卖出扣税 + 日兑付 + Bond 兑付出款）
- **Reward**：
  - `RewardDistributor` ✅（拆分 + Merkle claim + batchDistribute）
  - `ReferralReward/PerformanceReward/BombPool` ✅（方案B最小版：接收份额 + Merkle claim）
- **LiquidityManager**：✅ 已实现（最小版兜底：`withdrawLCVForRewards`）
- **AccessControl**：⚠️ 未实现（目前用 Ownable + mapping 白名单，后续可升级为分级权限）

---

## 二、各模块详细设计（分层说明）

### 2.1 Token 层

#### **EPHToken.sol**（标准 ERC20）
- **功能**：纯净 ERC20，无税收，10 亿总量，部署时一次性铸造
- **依赖**：无
- **关键点**：与 USDT 组 v3 交易对（项目方手动创建和管理）

#### **EPH-USDT Pancake v3 池**（外部依赖）⭐ 重要说明
- **定位**：作为**外部依赖**，不由合约管理，项目方手动创建和维护
- **作用**：
  1. **用户入口**：用户用 USDT 在 Pancake 买 EPH → 参与 LCV 生态
  2. **价格基准**：PriceOracle 读取 EPH/USDT 价格 → 计算 LCV 的 USDT 价值
  3. **债券计价**：用户下单时按 "U 计价"，实际支付 EPH
- **创建方式**（项目方手动操作）：
  1. 部署 EPHToken 后，在 Pancake v3 创建 EPH-USDT 池
  2. 设置初始价格（例如：1 EPH = 0.1 USDT，根据市场定价）
  3. 选择费率档（建议：0.25% 或 0.05%，根据预期交易量）
  4. 添加初始流动性（例如：100 万 EPH + 10 万 USDT）
  5. 获得 NFT 头寸，妥善保管（用于后续管理流动性）
- **管理方式**：
  - 项目方直接通过 Pancake v3 前端或 NonfungiblePositionManager 管理
  - 定期调整价格区间（如果需要）
  - 收取手续费（打到国库或项目方地址）
  - 合约**不参与**流动性管理，只读取价格
- **用户使用流程**：
  ```
  用户参与 LCV 生态的路径：
  1. 用户持有 USDT
  2. 在 Pancake 用 USDT 买 EPH（通过 EPH-USDT v3 池）
  3. 用 EPH 参与 LCV 生态：
     - 购买节点（NodeManager）
     - 债券下单（BondCore，按 U 计价但支付 EPH）
     - 在 Pancake 买 LCV（通过 LCV-EPH v2 池）
  ```
- **合约接口**：
  - `PriceOracle.getEPHPriceUSDT()` 读取 EPH/USDT 价格（只读）
  - 无写入操作
- **风险提示**：
  - ⚠️ 流动性不足会导致价格滑点过大
  - ⚠️ 项目方需要确保池子有足够深度
  - ⚠️ 价格波动会影响债券下单的实际 EPH 成本

#### **LCVToken.sol**（简化税收 ERC20）⭐ 重新设计
- **功能**：
  - 买税 3%（大节点 1.5%/小节点 1.5%）→ 转给 **NodeManager** 分配
  - 卖税 3%（大节点 1.5%/小节点 1.5%）→ 转给 **NodeManager** 分配（不再包含 20% 销毁）
  - **动态收益盈利税**（额外 0~25%）⭐ 简化实现：
    - 当 `from == UserWallet` 且 `to == Pair`（卖出）时
    - 调用 `UserWallet.calculateProfitTax()` 获取税额
    - ✅ 口径确认：**盈利税以 LCV 形式扣除并转入 `InteractionContract`**（作为“动态奖励兑付”的 LCV 储备）
    - ✅ 扣税方式确认：**从本次卖出总量里先扣税，再卖剩余部分**
    - **不再需要在 Token 层记录 DAPP 来源**（委托给 UserWallet）
  - 交易开关（默认只能卖不能买）
  - 白名单机制（✅ 最新确认已落地到 Milestone1 `LCVToken.sol`）：
    - **白名单地址买/卖/转账都无手续费**（等同免税）
    - 实现方式：在税逻辑里把 `whitelist[from] || whitelist[to]` 视为免税条件
    - 加白名单时会同步 `taxExempt[account]=true`
    - 移除白名单不会自动移除 `taxExempt`（避免误删关键系统地址的免税配置；如需取消免税用 `setTaxExempt(account,false)`）
  - **交互合约免税（买卖都免税）**：`InteractionContract` 在系统内承担“买 LCV 发奖/资金调度”等职责，为避免被 LCV 交易税影响，需加入免税名单（`taxExempt`），并且你已确认 **买入/卖出均免税**
- **状态存储**：
  - `address pair` 记录 LCV-EPH v2 Pair 地址
  - `address userWalletFactory` 识别 UserWallet（快速判断）
  - `address nodeManager` ⭐ 节点管理合约地址（接收税收）
  - `mapping(address => bool) whitelist` 白名单
  - `bool public buyEnabled` 买开关（默认 false）
  - `bool public sellEnabled` 卖开关（默认 true）
- **核心逻辑**：
  ```solidity
  function _transferBuy(address from, address to, uint256 amount) internal {
      uint256 tax = amount * 3 / 100;  // 3% 买税
      
      uint256 bigNodeTax = amount * 15 / 1000;   // 1.5%
      uint256 smallNodeTax = amount * 15 / 1000; // 1.5%
      
      // ⭐ 转给 NodeManager 分配
      _transfer(from, nodeManager, tax);
      INodeManager(nodeManager).distributeRewards(bigNodeTax, smallNodeTax);
      
      // 实际到账
      _transfer(from, to, amount - tax);
  }
  
  function _transferSell(address from, address to, uint256 amount) internal {
      uint256 baseTax = amount * 3 / 100;  // 3% 卖税
      
      uint256 bigNodeTax = amount * 15 / 1000;   // 1.5%
      uint256 smallNodeTax = amount * 15 / 1000; // 1.5%
      
      // ⭐ 节点税 → NodeManager
      _transfer(from, nodeManager, bigNodeTax + smallNodeTax);
      INodeManager(nodeManager).distributeRewards(bigNodeTax, smallNodeTax);
      
      // ⭐ 盈利税（额外）
      uint256 profitTax = 0;
      if (IUserWalletFactory(userWalletFactory).isUserWallet(from)) {
          // ✅ 最新确认：先扣卖滑点 3%，盈利税基数为 netAfterBase（而不是 amount）
          uint256 netAfterBase = amount - baseTax;
          profitTax = IUserWallet(from).calculateProfitTax(netAfterBase);
          if (profitTax > 0) {
              _transfer(from, interactionContract, profitTax);
          }
      }
      
      // 实际到账
      uint256 totalTax = baseTax + profitTax;
      // ✅ 口径确认：profitTax 是“用 LCV 表示的税额”，并且是“先扣税，再卖剩余”
      _transfer(from, to, amount - totalTax);
  }
  ```
- **依赖**：
  - `UserWalletFactory`（验证是否为 UserWallet）
  - `NodeManager`（接收并分配税收）
  - `InteractionContract`（接收盈利税）
- **风险点**：
  - 需要验证 `from` 是否为合法 UserWallet（防止伪造）
  - pair 未初始化时税收分配需降级处理
  - 销毁速度过快可能导致流通量快速减少

---

### 2.2 UserWallet 层 ⭐ 新增核心模块

#### **UserWalletFactory.sol**（UUPS Factory：ERC1967Proxy 工厂合约）
- **功能（与当前代码一致）**：
  - **创建钱包**：`createWallet(address user) returns (address wallet)`
    - 创建 OpenZeppelin `ERC1967Proxy`
    - 初始化：`UserWallet.initialize(owner(), user, EPH, LCV, interactionContract)`
    - 记录：`userWallets[user] = wallet`，并追加到 `allWallets`
  - **批量创建**：`batchCreateWallets(address[] users)`（已存在则跳过）
  - **查询**：`getWallet(user)` / `hasWallet(user)` / `totalWallets()` / `getWallets(offset,limit)`
- **状态存储（与当前代码一致）**：
  - `address public implementation`（新钱包使用的实现合约地址）
  - `address immutable EPH/LCV/interactionContract`
  - `mapping(address => address) userWallets`
  - `address[] allWallets`
- **关键设计点（建议你重点理解）**：
  - `UserWallet.owner()` **不是用户 EOA**，而是 **Factory.owner()（建议多签）**：用于升级/授权等“治理动作”
  - `UserWallet.user()` 才是“业务操作者”（用户本人），用于限制 `onlyUserOrAuthorized`
- **风险点**：
  - 需要防止重复创建（用户只能有一个钱包）
  - 升级安全：实现合约升级只影响“未来新钱包”；已部署钱包是否升级要由 owner 决策并走安全流程

#### **UserWallet.sol**（UUPS 用户委托钱包）⭐ 核心资金与记账
- **功能（与当前代码一致）**：
  - **初始化**：`initialize(owner, user, EPH, LCV, interactionContract)`（仅一次）
  - **EPH 充值/提现**：
    - `depositEPH(amount)` / `withdrawEPH(amount,to)`（仅 user 或授权合约）
  - **LCV 来源分离**：
    - `depositOtherLCV(amount)`：其他来源 LCV（视为 100% 盈利）
    - `recordDappLCV(amount, priceU)`：DAPP 来源 LCV 记账（由 RewardDistributor / 奖励模块调用）
  - **卖出委托**：
    - `sellLCV(sellAmount)`：把 LCV 转给 `InteractionContract`，由交互合约按“先扣 3% 再扣 25%”严格执行扣税并转 pair
  
  - **下单/复投扣款**：`deductForBond(uint256 amountU, bool useInternal) returns (uint256 actualEPH)`
    - 只能由 `BondCore` 调用（授权合约）
    - ✅ 最新确认：**两条复投路径都保留**
      - **useInternal=true（内部余额复投）**：✅ 你已选择 A —— **只允许使用“未领取利息/收益（U）”复投**（纯记账，不发生链上 EPH 转账），作为下一轮本金
      - **useInternal=false（钱包 EPH 复投）**：用户从 **EOA 钱包**支付等值 EPH（真实资产）
        - 你已补充：**用户领取了本金+利息到 EOA 之后，才会用 EOA 的 EPH 进行复投**
    - EOA 复投资金分配：按你们规则（90% 交互合约 / 10% 国库，可配置）
  
  - **提现**：`withdraw(address token, uint256 amount)`
    - 只能 `owner` 调用
    - 检查可提现额度（查询 `BondCore` 债券释放进度）
    - 如果是 LCV 且提现到 EOA：触发盈利税计算
  
  - **计算盈利税**：`calculateProfitTax(uint256 sellAmount) returns (uint256 taxAmount)`
    - ✅ 最新确认：盈利税的计算基数不是“用户输入的卖出总量”，而是 **先扣卖滑点 3% 后的净额**（`netAfterBase`）
    - ✅ 最新确认：卖出/扣税的来源顺序为 **先其他来源、后 DAPP 来源**
    - 其他来源：视为 **100% 盈利** → `tax = otherNetAmount * 25%`
    - DAPP 来源：只对“盈利部分”征税：
      - 若 `currentPriceU <= avgCostU`：`tax = 0`
      - 若 `currentPriceU > avgCostU`：`tax = (currentPriceU - avgCostU) / currentPriceU * dappNetAmount * 25%`
    - ✅ 新增确认：若 DAPP 来源余额变为 0，则 `totalCostU` 与 `avgCostU` 需要清 0（避免除零/脏数据）
    - 返回税额（LCV 数量）

  - **卖出流程（✅ 精确按你最新口径：先扣 3% 再扣 25%）**：
    - 目标：严格实现你给的例子与规则：
      - 卖出总量 `S`（LCV）
      - 先扣 **卖滑点/卖税** `baseTax = floor(S * 3%)`，得到 `netAfterBase = S - baseTax`
      - 再在 `netAfterBase` 上计算并扣 **盈利税 25%**（按 other / dapp 拆分）
    - ⚠️ 实现提醒（很关键，避免“顺序不一致”）：
      - 如果直接让 `UserWallet` 把 `S` 转给 pair，`LCVToken` 会在这次 transfer 内部立刻扣 3%；
        但此时 `netAfterBase` 已经在 pair 侧，`UserWallet` 很难再“从剩余 77% 里扣 LCV 盈利税”而不影响 swap。
      - 因此建议的可执行方案是：**卖出通过 `InteractionContract` 代理执行**（因为它是 `taxExempt`，可以避免 LCVToken 自动扣税），
        并在 `InteractionContract` 内**手动**按规则先扣 3%（节点），再扣 25% 盈利税（按 4/6/10/5 分配），最后把剩余部分拿去 swap。
    - 伪流程（面向实现/测试，可直接照此写代码）：
      1. `UserWallet` 发起卖出请求：`sellLCV(S)`
      2. `UserWallet` 计算来源拆分（仅做“记账拆分”，不做 swap）：
         - `otherUsed = min(otherBalance, S)`
         - `dappUsed  = S - otherUsed`
      3. 计算卖滑点（3%）并按来源顺序扣减（先 other 后 dapp）：
         - `baseTax = floor(S * 3 / 100)`
         - `baseTaxFromOther = min(otherUsed, baseTax)`
         - `baseTaxFromDapp  = baseTax - baseTaxFromOther`
         - `otherNet = otherUsed - baseTaxFromOther`
         - `dappNet  = dappUsed  - baseTaxFromDapp`
         - `netAfterBase = otherNet + dappNet`（应等于 `S - baseTax`）
      4. 计算盈利税（25%）：
         - `otherProfitTax = floor(otherNet * 25 / 100)`（其他来源 100% 盈利）
         - `dappProfitTax = 0`
           - 若 `currentPriceU > avgCostU`：
             - 先算“盈利占比” \(p = (currentPriceU - avgCostU) / currentPriceU\)
             - `dappProfitTax = floor(dappNet * p * 25%)`
      5. 代理执行（InteractionContract）：
         - 先把 `baseTax` 对应的 LCV 分配到：big/small/burn（按 1.5/1.5/20）
         - 再把 `otherProfitTax + dappProfitTax` 的 LCV 留在 `InteractionContract`（作为发奖储备）
         - 最后将 `netAfterBase - profitTax` 的 LCV 去 swap
      6. 卖出后状态更新：
         - `otherBalance -= otherUsed`
         - DAPP 来源数量/成本按 `dappUsed` 扣减（若扣到 0，则清 0 均价与成本累计）
  
  - **查询余额**：`balanceOf(address token) returns (uint256)`
  - **查询 DAPP 来源详情**：`getDappSource() returns (uint256 amount, uint256 avgCostU)`

- **状态存储**：
  - `address public owner` 用户地址（EOA）
  - `bool private initialized` 初始化标记
  - `mapping(address => uint256) public balances` 代币余额（EPH/LCV/USDT）
  - `DappSource public dappSource` DAPP 来源记录
    ```solidity
    struct DappSource {
        uint256 lcvAmount;      // DAPP 来源的 LCV 数量
        uint256 totalCostU;     // 累计成本（U 计价）
    }
    ```
  - **成本均价（avgCostU）计算公式（✅ 按你最新例子更新）**：
    - **核心公式**：`avgCostU = totalCostU / lcvAmount`
    - **等价理解**：均价 = 总花费（U） ÷ 总持有数量（LCV）
    - **例子**：
      - 第一次：用 100U 买入 100 个 ABC → 单价 1.0U/ABC
      - 第二次：价格上涨到 1.5U/ABC，再投入 100U → 得到 66.666666 ABC
      - 总花费：`200U`
      - 总持有：`166.666666 ABC`
      - 均价：`200 / 166.666666 = 1.2 U/ABC`
    - **Solidity 记账建议（1e18 精度）**：
      - `totalCostU` 用 1e18 表示 U
      - `lcvAmount` 用 1e18 表示 LCV
      - 则：`avgCostU = (totalCostU * 1e18) / lcvAmount`（得到 1e18 精度的 U/LCV）
  - `mapping(address => bool) public authorizedContracts` 授权合约（BondCore/RewardDistributor）

- **依赖**：
  - `PriceOracle`（查询 LCV 实时价格）
  - `BondCore`（查询用户债券释放进度，判断可提现额度）
  - `InteractionContract`（接收盈利税）

- **风险点**：
  - **初始化防护**：必须确保 `initialize` 只执行一次
  - **授权管理**：需要严格控制哪些合约可以操作 UserWallet
  - **盈利税计算精度**：DAPP 来源成本均价计算需防止除零/溢出
  - **升级模式（当前实现）**：UUPS + ERC1967Proxy（可升级，但必须由 owner 严格控制升级权限与流程）

---

### 2.3 Account 层 ⭐ 集成 UserWallet

### 2.3 Account 层 ⭐ 集成 UserWallet

#### **AccountManager.sol**（账号与推荐关系管理）⭐ 调整
- **功能**：
  - **账号注册**：`register(address user, address referrer)` ⭐ 集成 UserWallet
    - 前端调用，记录推荐关系（上级、直推、间推）
    - **自动创建 UserWallet**：调用 `UserWalletFactory.createWallet(user)`
    - 记录 wallet 地址到 `AccountInfo.wallet`
    - 注册成功后，中心化后台同步
  - **账号修改**：`updateAccount(address oldUser, address newUser)` 仅管理员
    - 迁移旧账号的推荐关系、订单关联
    - ⭐ **迁移 UserWallet 所有权**：调用 `oldWallet.transferOwnership(newUser)`
    - **不迁移节点份数**（节点份数由 NodeManager 独立管理）
  - **查询推荐关系**：`getReferrer(address user)` / `getDirectReferrals(address user)`
  - **同步中心化账号**：批量导入历史账号（仅初始化时）
    - 为历史账号批量创建 UserWallet
- **状态存储**：
  - `mapping(address => AccountInfo) public accounts` 账号信息
    ```solidity
    struct AccountInfo {
        address referrer;       // 推荐人
        address wallet;         // ⭐ UserWallet 地址
        uint8 level;           // 等级（V0~V6）
        bool registered;       // 注册标记
    }
    ```
  - `mapping(address => address[]) public directReferrals` 直推列表
- **依赖**：`UserWalletFactory`（创建钱包）
- **风险点**：
  - 账号修改需确保 UserWallet 所有权正确转移
  - 批量导入历史账号时 gas 消耗（可分批次）
  - ✅ 新增等级规则：**买节点赠送 V1**；且**只要持有任意节点，等级不会降到 V1 以下**（由 `NodeManager` + `AccountManager` 联动保证）

---

### 2.4 Node 层（节点管理）⭐ 新增核心模块

#### **NodeManager.sol**（节点购买与税收分配）
- **功能**：
  - **节点配置管理**：
    - 管理大节点/小节点的价格、供应量、权重
    - 管理员可调整配置（价格、上限、权重比例）
  
  - **购买节点（链上支付，当前实现）**：
    - `BuyNode.buyNode(...)`：用户 **USDT 支付**，通过 Router 模拟换币后按规则分账到 `vaults`，并调用 `NodeManager.recordPurchase(user, nodeType, shares, orderId)`
    - `ThreeBuyNode.buyNode(orderId, ...)`：同样是 **USDT 链上支付**，但分账规则为 **95%→vaults，5%→DeBoxShares**，并调用同一个 `NodeManager.recordPurchase(...)`
    - ✅ 重点：**NodeManager 不负责收钱/换币**，只负责“记录节点份数 + 分红权重 + 奖励提取”
    - ✅ 兼容性：`orderId` 字段保留用于对齐旧项目事件/订单结构（便于前后端沿用）
  
  - **税收分配**（由 LCVToken 调用）：`distributeRewards(uint256 bigAmount, uint256 smallAmount)`
    - 计算总权重：`totalBigWeight` / `totalSmallWeight`
    - 按权重分配到每个节点持有者
    - 累积奖励到 `pendingRewards` 映射
    - **不立即发放**（节省 gas，由用户主动提取）
  
  - **提取奖励**：`claimRewards()`
    - 查询用户待提取奖励
    - 转账到用户 UserWallet（推荐）或 EOA
    - 更新已提取记录
    - 触发：`RewardsClaimed` 事件
  
  - **查询接口**：
    - `getUserNode(address user)` 查询用户节点持仓
    - `getPendingRewards(address user)` 查询待提取奖励
    - `getTotalNodes(NodeType nodeType)` 查询已售出节点总数
    - `getNodeConfig(NodeType nodeType)` 查询节点配置
  
  - **同步历史数据**：`syncHistoricalNodes(address[] users, uint256[] bigShares, uint256[] smallShares)`
    - 批量导入中心化系统的历史节点数据
    - 只能在初始化阶段调用（仅 owner，有时间锁）
    - 分批导入（每次最多 100 个地址）

- **状态存储**：
  ```solidity
  // 节点类型枚举
  enum NodeType { SMALL, BIG }
  
  // 节点配置
  struct NodeConfig {
      uint256 price;           // 购买价格（EPH，仅链上购买使用）
      uint256 maxSupply;       // 最大供应量（份数）
      uint256 totalSold;       // 已售出数量
      uint256 rewardWeight;    // 分红权重（1 份 = 多少权重）
  }
  
  // 用户节点持仓
  struct UserNode {
      uint256 bigNodeShares;      // 大节点份数
      uint256 smallNodeShares;    // 小节点份数
      uint256 totalRewards;       // 累计奖励（LCV）
      uint256 claimedRewards;     // 已提取奖励
      uint256 lastClaimTime;      // 上次提取时间
  }
  
  // ⭐ 法币购买记录（用于审计，不涉及链上资金）
  struct FiatPurchase {
      address user;
      NodeType nodeType;
      uint256 shares;
      uint256 fiatAmount;     // 用户支付的法币金额（例如：1000 CNY）
      string orderId;         // 订单号（对应中心化后台的支付订单）
      uint256 timestamp;
  }
  
  mapping(NodeType => NodeConfig) public nodeConfigs;
  mapping(address => UserNode) public userNodes;
  mapping(address => uint256) public pendingRewards;  // 待提取奖励（gas 优化）
  
  address public operator;                    // ⭐ 运营方地址（可调用法币购买接口）
  mapping(string => bool) public usedOrderIds;  // ⭐ 已使用的订单号（防止双花）
  FiatPurchase[] public fiatPurchaseHistory;  // ⭐ 法币购买历史（审计用）
  
  bool public historicalSyncLocked;  // 历史数据同步锁（防止重复导入）
  ```

- **依赖**：
  - `EPHToken`（链上购买时扣除 EPH）
  - `LCVToken`（发放奖励）
  - `UserWalletFactory`（获取用户 UserWallet）
  - `Treasury`（接收购买款）
  - `AccountManager`（验证用户已注册）

- **风险点**：
  - **税收分配 gas 消耗**：如果节点持有者很多（例如 1000+），单次分配可能 gas 爆炸
    - **方案**：不立即分配，只累积 `pendingRewards`，由用户主动 claim
  - **权重计算精度**：需要用定点数（WAD）防止精度损失
  - **历史数据同步**：需要确保数据准确性，防止重复导入
  - ⭐ **法币购买风险**：
    - **运营方权限滥用**：operator 可以任意增加节点份数 → 需要多签 + 监控
    - **订单号重复**：同一笔支付被重复使用 → 订单号去重（usedOrderIds）
    - **法币收入不透明**：链上无法验证项目方是否真的收到法币 → 只能靠项目方信用
    - **建议**：定期用法币收入购买 EPH，充值到 Treasury（增强透明度）

- **推荐配置**：
  | 参数 | 大节点 | 小节点 |
  |------|-------|-------|
  | 购买价格 | 1000 EPH/份 | 100 EPH/份 |
  | 最大供应量 | 1000 份 | 10000 份 |
  | 分红权重 | 1 份 = 10 权重 | 1 份 = 1 权重 |
  | 税收分配 | 2% | 1% |

---

### 2.4 Bond 层（债券核心）⭐ 集成 UserWallet

#### **BondCore.sol**（订单管理）⭐ 调整
- **功能**：
  - **下单**：`createBond(uint8 packageId, uint256 amountU, bool useInternal)` ⭐ 调整
    - **限制检查**：⚠️ 严格的风控规则
      ```solidity
      // 1. 未到期订单数量限制
      require(activeBondCount[msg.sender] < maxActiveBonds, "Too many active bonds");
      // 默认：5个，管理员可调整
      
      // 2. 入金金额限制
      require(amountU >= minBondAmount, "Amount too low");   // 默认：300U
      require(amountU <= maxBondAmount, "Amount too high");  // 默认：1000U
      // 管理员可调整
      
      // 3. 下单冷却限制
      require(block.timestamp >= lastBondTime[msg.sender] + bondCooldown, "Cooldown");
      // 默认：60秒，管理员可调整
      
      // 4. 每次只能下1单（不支持批量下单）
      ```
    
    - **限制说明**：
      | 限制类型 | 默认值 | 可调整 | 目的 |
      |---------|-------|-------|------|
      | 未到期订单上限 | 5个 | ✅ | 防止单地址占用资源 |
      | 最低入金 | 300U | ✅ | 防止垃圾订单 |
      | 最高入金 | 1000U | ✅ | 控制单笔风险 |
      | 下单冷却 | 60秒 | ✅ | 防止刷单攻击 |
      | 批量下单 | 不支持 | ❌ | 简化逻辑 |
    
    - **验证流程**：
      1. 验证：未到期订单数 < 上限
      2. 验证：入金金额在 300-1000U 范围内
      3. 验证：距离上次下单已过60秒
      4. 验证：套餐ID有效（0/1/2）
    
    - **支付流程**：
      - 如果 `useInternal=true`：扣除 UserWallet 的 **内部利息/收益 U 余额**（`internalInterestU`，纯记账）
      - 否则：调用 `UserWallet.deductForBond(amountU, false)` 从 EOA 扣 EPH
    
    - **状态更新**：
      - 创建订单：`bonds[bondId] = Bond(...)`
      - 增加计数：`activeBondCount[msg.sender]++` ⭐
      - 记录时间：`lastBondTime[msg.sender] = block.timestamp` ⭐
      - 添加到列表：`userBonds[msg.sender].push(bondId)`
    
    - **订单到期**：
      - 订单到期且本金全部释放后，自动减少未到期订单计数
      - `activeBondCount[msg.sender]--`
      - 用户可以下新单
    
    - **管理员接口**：
      ```solidity
      // 调整未到期订单上限（初期5个，后期可放宽到10个）
      function setMaxActiveBonds(uint256 _max) external onlyAdmin;
      
      // 调整入金限制（初期300-1000U，后期可放宽到1000-5000U）
      function setBondAmountLimits(uint256 _min, uint256 _max) external onlyAdmin;
      
      // 调整冷却时间（30-300秒范围）
      function setBondCooldown(uint256 _cooldown) external onlyAdmin;
      ```
    
    - **查询接口**（前端使用）：
      ```solidity
      // 检查是否可下单
      function canCreateBond(address user, uint256 amountU) 
          external view returns (bool, string memory reason);
      
      // 返回：(true, "") 或 (false, "Too many active bonds")
      //       (false, "Amount too low")
      //       (false, "Cooldown: 30s")
      
      // 查询用户未到期订单列表
      function getActiveBonds(address user) external view returns (uint256[] memory);
      
      // 查询冷却剩余时间
      function getCooldownRemaining(address user) external view returns (uint256);
      ```
  - **复投**：`reinvest(uint256 bondId, bool useInternal)` ⭐ 用户主动选择
    - **触发方式**：前端有复投开关，用户主动选择是否复投
      - 每个阶段结束时（Day 10/20/30/40/50），前端弹窗提示
      - 用户可以选择：复投 / 不复投 / 延迟决策
    
    - **复投时机**：每 10 天结算后可复投
      - 30天套餐：2次复投机会（Day 10, Day 20）
      - 60天套餐：5次复投机会（Day 10, 20, 30, 40, 50）
      - ⭐ **最后一轮不需要复投**（Day 21-30 / Day 51-60）
    
    - **复投金额**：当前阶段利息的 50%
      - 例如：前10天利息36U → 复投18U
      - ⭐ **最后一轮利息全拿**（不需要复投，不触发动态奖励）
    
    - **复投方式**：
      - **方式A**：用未领取的收益复投（`useInternal=true`）
        - 扣除 UserWallet 的 **内部利息/收益 U 余额**（纯记账）
        - 不消耗 EPH ✅
      - **方式B**：用钱包 EPH 复投（`useInternal=false`）
        - 从用户 EOA 扣除等值 EPH
        - 90% 留 UserWallet，10% 打 Treasury
        - 消耗 EPH（按实时汇率）
    
    - **复投效果**：
      - 合约标记：`bond.stageReinvested[currentStage] = true` ⭐
      - 复投利息变成新本金
      - 下一阶段的利息基于新本金计算
      - 触发动态奖励发放：`RewardDistributor.distributeRewards(user, reinvestAmount)`
    
    - **不复投接口**：`skipReinvest(uint256 bondId)`
      - 用户明确选择不复投时调用
      - 合约标记：`bond.stageReinvested[currentStage] = false` ⭐
      - 后续阶段**没有利息产生** ❌
      - 只释放本金，不释放利息
      - 之前累计的利息可以随时领取（但失去后续复利）
    
    - **查询接口**：`canReinvest(uint256 bondId) returns (bool, uint256)`
      - 前端定时调用，检查是否到了复投时间点
      - 返回：是否可复投 + 可复投金额
      - 用于前端弹窗提示
    
    - **延迟复投**：
      - 用户可以延迟选择（例如Day 10不操作，Day 15才复投）
      - 未复投期间：只释放本金，利息为0 ❌
      - 复投后：恢复利息释放，但基于较小的本金（因为延迟期间继续释放了本金）
      - 惩罚：损失延迟期间的利息 + 后续利息基础变小
    
    - **前端交互流程**：
      ```
      每个阶段结束时：
      1. 前端调用 canReinvest(bondId)
      2. 如果返回 true，弹出复投提示窗口
      3. 用户选择：
         - 开启复投开关 + 点击"确认复投" → 调用 reinvest(bondId, true/false)
         - 关闭复投开关 + 点击"全部提现" → 调用 skipReinvest(bondId)
         - 不做任何操作 → 延迟决策（后续可补救）
      4. 合约更新状态，前端刷新数据
      ```
  - **提现本金/利息**：`claimPrincipal(bondId)` / `claimInterest(bondId)` ⭐ 调整
    - **本金提现**：
      - 计算可提现本金：已释放本金 - 已提现本金
      - 释放后随时可提 ✅
      - 查询实时汇率：`PriceOracle.getEPHPriceUSDT()`
      - 转换为 EPH：`amountU / ephPrice = ephAmount`
      - 打到 UserWallet：`InteractionContract.transferEPH(userWallet, ephAmount)`
    
    - **利息提现**：
      - 计算可提现利息：已释放利息 - 已提现利息
      - 随时可提（不需要等套餐结束）✅
      - ⚠️ **前面几轮的利息**：建议复投（否则后续没有利息）
      - ✅ **最后一轮的利息**：全拿（不需要复投，不触发动态奖励）
      - 转换为 EPH 打到 UserWallet
    
    - **用户选择**：
      - 继续留在 UserWallet（用于下次下单/复投）
      - 提现到 EOA（调用 `UserWallet.withdraw()`）
        - 如果是 LCV：触发盈利税计算
        - 如果是 EPH：直接提现
  - **每日释放计算**（调用 `BondRelease` 库）：
    - 10 天套餐：均匀释放本金，固定利息 0.6%
    - 30/60 天套餐：分 3 阶段释放本金，每 10 天复投后释放复利

- **状态存储**：
  ```solidity
  struct Bond {
      address owner;                    // 订单所有者
      uint8 packageId;                  // 套餐ID（0=10天，1=30天，2=60天）
      uint256 principal;                // 原始本金（U计价）
      uint256 startTime;                // 开始时间
      uint256 dailyRate;                // 锁定时的日利率（下单时的利率）
      
      // 本金释放追踪
      uint256 releasedPrincipal;        // 已释放本金（U计价）
      uint256 claimedPrincipal;         // 已提现本金（U计价）
      
      // 利息释放追踪
      uint256 releasedInterest;         // 已释放利息（U计价）
      uint256 claimedInterest;          // 已提现利息（U计价）
      
      // 复投追踪 ⭐ 关键
      uint8 currentStage;               // 当前阶段（1-3或1-6）
      uint256[] reinvestedAmounts;      // 每次复投的金额数组
      uint256[] reinvestTimestamps;     // 每次复投的时间戳数组
      bool[] stageReinvested;           // 每个阶段是否复投（用于判断是否有利息）
      
      // 最后更新时间（用于计算延迟复投）
      uint256 lastUpdateTime;           // 上次更新时间
  }
  
  mapping(uint256 => Bond) public bonds;              // 订单详情
  mapping(address => uint256[]) public userBonds;     // 用户订单列表
  mapping(address => uint256) public lastBondTime;    // ⭐ 上次下单时间（冷却）
  mapping(address => uint256) public activeBondCount; // ⭐ 当前未到期订单数
  uint256 public nextBondId;                          // 下一个订单ID
  
  // ⭐ 限制参数（管理员可调整）
  uint256 public maxActiveBonds = 5;      // 最多未到期订单数
  uint256 public minBondAmount = 300e18;  // 最低入金（300U）
  uint256 public maxBondAmount = 1000e18; // 最高入金（1000U）
  uint256 public bondCooldown = 60;       // 下单冷却（60秒）
  ```
- **依赖**：
  - `BondPackages`（套餐配置）
  - `BondRelease`（释放公式库）
  - `UserWalletFactory`（获取用户钱包地址）
  - `InteractionContract`（EPH 资金池管理）
  - `RewardDistributor`（触发动态奖励）
- **风险点**：
  - UserWallet 余额不足时需明确提示
  - 复投公式极其复杂（延迟复投、多阶段本金/利息计算）
  - 需要精确到"天"的时间戳，注意时区统一（UTC 或链上 block.timestamp）

#### **BondPackages.sol**（套餐配置库）
- **功能**：
  - 管理 3 种套餐参数（周期、初始/上限利率、单/复利）
  - 利率增长规则：
    - 从全网首次入金开始计时，每 60 天触发一次增长
    - 10 天套餐：不增长（固定 0.6%）
    - 30 天套餐：1.2% → 1.3% → 1.4%（每次 +0.1%）
    - 60 天套餐：1.4% → 1.5% → 1.6%（每次 +0.1%）
    - 仅对新订单生效

- **套餐参数表**：⭐ 补充
  | 套餐ID | 套餐名称 | 周期 | 初始日利率 | 上限日利率 | 利息类型 | 最低入金 |
  |-------|---------|------|-----------|-----------|---------|---------|
  | 0 | AI流动性债券 | 10天 | 0.6% | 0.6%（不增长）| 单利 | 300U |
  | 1 | BOOST流动性债券 | 30天 | 1.2% | 1.4% | 复利 | 300U |
  | 2 | ALPHA流动性债券 | 60天 | 1.4% | 1.6% | 复利 | 300U |

- **收益计算示例**（300U本金）：
  | 套餐 | 不复投收益 | 复投2次收益 | 收益率 |
  |------|-----------|------------|--------|
  | 10天 | 18U（300×0.6%×10）| - | 6% |
  | 30天 | 108U（300×1.2%×30）| 114.61U | 36%~38.2% |
  | 60天 | 252U（300×1.4%×60）| ~300U | 84%~100% |

- **状态存储**：
  ```solidity
  struct Package {
      uint8 duration;           // 周期（10/30/60天）
      uint256 baseRate;         // 初始日利率（WAD精度：0.6% = 6e15）
      uint256 maxRate;          // 上限日利率
      uint256 rateIncrement;    // 每次增长幅度（0.1% = 1e15）
      bool isCompound;          // 是否复利（true=复利，false=单利）
      uint256 minAmount;        // 最低入金（300U）
      uint256 currentRate;      // 当前日利率（会根据增长次数变化）
  }
  
  Package[3] public packages;
  uint256 public firstDepositTime;    // 全网首次入金时间
  uint8 public rateIncreaseCount;     // 已增长次数（最多 2 次）
  uint256 public constant RATE_INCREASE_INTERVAL = 60 days;  // 增长间隔
  ```

- **核心接口**：
  ```solidity
  // 获取当前有效利率（根据下单时间）
  function getCurrentRate(uint8 packageId) external view returns (uint256);
  
  // 检查并触发利率增长（任何人可调用）
  function triggerRateIncrease() external;
  
  // 查询下次利率增长时间
  function getNextIncreaseTime() external view returns (uint256);
  ```

- **依赖**：无
- **风险点**：需确保利率增长触发时机准确，老订单不受影响

#### **BondRelease.sol**（释放公式库）⭐ 完整公式
- **功能**：纯计算库，实现 3 种套餐的本金/利息释放公式
  
  - **10 天套餐（单利）**：
    ```solidity
    // 每日释放本金
    dailyPrincipal = totalPrincipal / 10
    
    // 每日释放利息（固定）
    dailyInterest = totalPrincipal * 0.6%
    
    // 示例：300U 本金
    // Day 1-10: 每日本金 30U + 利息 1.8U = 31.8U
    // 总计：本金 300U + 利息 18U = 318U（6% 收益率）
    ```
  
  - **30 天套餐（复利）**：⭐ 完整数学公式
    
    **本金释放规则**：
    ```solidity
    // 阶段1（Day 1-10）：
    dailyPrincipal_Stage1 = totalPrincipal / 30
    // 例子：300U / 30 = 10U/天
    // 10天累计：100U
    
    // 阶段2（Day 11-20）：
    // 当前可释放本金 = 原始本金 - 已释放 + 第一次复投利息
    currentPrincipal_Stage2 = totalPrincipal 
                             - (totalPrincipal / 30 * 10)  // 前10天已释放
                             + (stage1Interest * 50%)      // 复投利息变成新本金 ⭐
    
    dailyPrincipal_Stage2 = currentPrincipal_Stage2 / (30 - 10)
    // 例子：(300U - 100U + 18U) / 20 = 218U / 20 = 10.9U/天
    // 10天累计：109U
    
    // 阶段3（Day 21-30）：
    currentPrincipal_Stage3 = totalPrincipal
                             - (stage1Released + stage2Released)  // 前20天已释放
                             + (stage1Interest * 50%)             // 第一次复投
                             + (stage2Interest * 50%)             // 第二次复投
    
    dailyPrincipal_Stage3 = currentPrincipal_Stage3 / (30 - 20)
    // 例子：(300U - 209U + 18U + 13.08U) / 10 = 122.08U / 10 = 12.208U/天
    // 10天累计：122.08U
    
    // 验证：100U + 109U + 122.08U = 331.08U = 300U + 18U + 13.08U ✅
    ```
    
    **利息释放规则**：
    ```solidity
    // 阶段1（Day 1-10）：
    dailyInterest_Stage1 = totalPrincipal * dailyRate
    // 例子：300U * 1.2% = 3.6U/天
    // 10天累计：36U
    
    // 阶段2（Day 11-20）：
    // 准时复投（Day 10当天）：
    newPrincipal_Stage2 = totalPrincipal 
                         - (totalPrincipal / 30 * 10)
                         + (stage1Interest * 50%)
    dailyInterest_Stage2_OnTime = newPrincipal_Stage2 * dailyRate
    // 例子：218U * 1.2% = 2.616U/天
    // 10天累计：26.16U
    
    // 延时复投（例如Day 15）：
    delayDays = 5
    delayedReleasedPrincipal = dailyPrincipal_Stage2 * delayDays  // 延时期间释放的本金
    
    newPrincipal_Stage2_Delayed = totalPrincipal
                                 - (totalPrincipal / 30 * 10)
                                 - delayedReleasedPrincipal  // 惩罚：多释放的本金 ⚠️
                                 + (stage1Interest * 50%)
    
    dailyInterest_Stage2_Delayed = newPrincipal_Stage2_Delayed * dailyRate
    // 例子：(300U - 100U - 54.5U + 18U) * 1.2% = 163.5U * 1.2% = 1.962U/天
    // 损失：2.616U - 1.962U = 0.654U/天 ⚠️
    
    // 阶段3（Day 21-30）：
    // 准时复投：
    newPrincipal_Stage3 = totalPrincipal
                         - (stage1Released + stage2Released)
                         + (stage1Interest * 50%)
                         + (stage2Interest * 50%)
    dailyInterest_Stage3_OnTime = newPrincipal_Stage3 * dailyRate
    // 例子：122.08U * 1.2% = 1.465U/天
    // 10天累计：14.65U
    
    // 延时复投（例如Day 25）：
    delayDays = 5
    delayedReleasedPrincipal = dailyPrincipal_Stage3 * delayDays
    
    newPrincipal_Stage3_Delayed = totalPrincipal
                                 - (stage1Released + stage2Released)
                                 - delayedReleasedPrincipal
                                 + (stage1Interest * 50%)
                                 + (stage2Interest * 50%)
    
    dailyInterest_Stage3_Delayed = newPrincipal_Stage3_Delayed * dailyRate
    // 惩罚：利息基础减少
    ```
    
    **完整示例（300U，30天，1.2%，准时复投）**：
    ```
    Day 1-10：
      每日本金：10U，每日利息：3.6U
      累计：本金100U，利息36U
    
    Day 10：复投18U
    
    Day 11-20：
      每日本金：10.9U，每日利息：2.616U
      累计：本金109U，利息26.16U
    
    Day 20：复投13.08U
    
    Day 21-30：
      每日本金：12.208U，每日利息：1.465U
      累计：本金122.08U，利息14.65U
    
    总结：
      总释放本金：331.08U（含复投31.08U）
      总释放利息：76.81U
      总收益：107.89U（35.96%收益率）✅
    ```
  
  - **60 天套餐（复利）**：⭐ 补充说明
    ```solidity
    // 逻辑与30天套餐完全相同，只是阶段数更多
    
    // 6个阶段（每10天一个阶段）：
    // Stage 1: Day 1-10
    // Stage 2: Day 11-20
    // Stage 3: Day 21-30
    // Stage 4: Day 31-40
    // Stage 5: Day 41-50
    // Stage 6: Day 51-60（最后一轮，利息全拿）✅
    
    // 5次复投机会（Day 10/20/30/40/50）
    
    // 每个阶段的公式与30天套餐一致：
    currentPrincipal = totalPrincipal 
                      - releasedPrincipal 
                      + sum(allReinvestedInterest * 50%)
    
    dailyPrincipal = currentPrincipal / remainingDays
    dailyInterest = currentPrincipal * dailyRate
    
    // 60天套餐日利率：1.4%~1.6%（根据全网时间增长）
    
    // 预期收益率（全程复投）：
    // - 初始利率1.4%：~84%
    // - 最高利率1.6%：~96%
    
    // 示例（300U，60天，1.4%，全程复投）：
    // Stage 1: 利息 42U → 复投21U
    // Stage 2: 利息 33.67U → 复投16.84U
    // Stage 3: 利息 26.89U → 复投13.45U
    // Stage 4: 利息 21.43U → 复投10.72U
    // Stage 5: 利息 17.05U → 复投8.53U
    // Stage 6: 利息 13.54U → 全拿13.54U ✅
    // 总收益：~84% (252U)
    ```
    
    **⚠️ 不复投规则（60天套餐）**：
    ```solidity
    // 场景A：全程复投（5次）
    // 总收益：~252U（84%收益率）✅
    
    // 场景B：前3次复投，后2次不复投
    // Stage 1-3：有利息（复投）
    // Stage 4-6：利息为0（不复投）❌
    // 总收益：约120U（40%收益率）
    // 损失：132U
    
    // 场景C：第1次复投，后续全不复投
    // Stage 1：利息42U（复投21U）
    // Stage 2-6：利息0 ❌
    // 总收益：42U（14%收益率）
    // 损失：210U
    
    // 场景D：完全不复投
    // Stage 1：利息42U
    // Stage 2-6：利息0 ❌
    // 总收益：42U（14%收益率）
    // 几乎没意义，不如选10天套餐
    ```

- **依赖**：无（纯计算库）
- **风险点**：
  - 公式极其复杂，需要单元测试覆盖所有边界（准时/延迟/不复投）
  - 浮点数精度问题（建议用 WAD/RAY 定点数：1e18 精度）
  - 60天套餐有6个阶段，需要正确追踪每个阶段的复投状态
  - 延时复投的惩罚计算需要精确记录延时天数

---

### 2.6 Reward 层（动态收益分配）⭐ 完整更新

#### **RewardDistributor.sol**（分配总控）⭐ 完整规则
- **功能**：
  - **奖励来源**：用户复投利息的 50%
    - 用户复投18U → 动态奖励池18U
    - 第二天0点后首次交互时，用EPH买LCV发奖
  
  - **分配比例**：⭐ 完整版
    | 模块 | 比例 | 说明 |
    |------|-----|------|
    | 节点奖励 | 8% | 小节点5% + 大节点3%（按权重分配）|
    | 推广奖励 | 15% | 直推5% + 间推10% |
    | 小区业绩 | 50% | 按加成后的小区业绩分配 |
    | LP奖励 | 15% | 打到LiquidityManager |
    | 动态税 | 7% | 打到项目方固定地址 |
    | 爆破池 | 5% | 累积到明天的爆破池 |
    | **总计** | **100%** | ✅ |
  
  - **分配流程**：
    ```solidity
    // 1. 用户复投触发
    function onReinvest(address user, uint256 amount) external onlyBondCore {
        uint256 rewardPool = amount; // 复投金额的50%
        
        // 2. 立即分配（记账）
        nodeRewards += rewardPool * 8 / 100;       // 8%
        referralRewards += rewardPool * 15 / 100;  // 15%
        performanceRewards += rewardPool * 50 / 100; // 50%
        lpRewards += rewardPool * 15 / 100;        // 15%
        dynamicTax += rewardPool * 7 / 100;        // 7%
        
        // 3. 累积到明天的爆破池（今天下单，明天发奖）
        tomorrowBombPool += rewardPool * 5 / 100;  // 5%
        
        // 4. 记录待发放奖励
        dailyRewardPoolU += rewardPool;
    }
    
    // 第二天0点后首次交互
    function distributeRewards() external {
        require(block.timestamp >= lastDistributeTime + 1 days, "Too early");
        
        // 1. 用EPH买LCV
        uint256 lcvAmount = interactionContract.buyLCV(dailyRewardPoolU);
        
        // 2. 分配给各个模块
        nodeManager.distributeRewards(lcvAmount * 8 / 100);
        referralReward.distribute(lcvAmount * 15 / 100);
        performanceReward.distribute(lcvAmount * 50 / 100);
        liquidityManager.deposit(lcvAmount * 15 / 100);
        treasury.transfer(lcvAmount * 7 / 100);
        
        // 3. 爆破池已经在昨天累积了，今天开始分配
        
        // 4. 重置
        dailyRewardPoolU = 0;
        lastDistributeTime = block.timestamp;
    }
    ```

- **状态存储**：
  - `uint256 dailyRewardPoolU` 当日待分配的 U
  - `uint256 tomorrowBombPool` 明天的爆破池累积
  - `uint256 lastDistributeTime` 上次分配时间
  
- **依赖**：
  - `NodeManager`（节点奖励分配）
  - `ReferralReward`（推广奖励）
  - `PerformanceReward`（小区业绩）
  - `BombPool`（爆破池）
  - `LiquidityManager`（LP奖励）
  - `InteractionContract`（买 LCV）
  
- **风险点**：
  - 需要确保"第二天触发"机制可靠
  - 分配精度问题（确保总和 = 100%）
  - 批量发奖时 gas 消耗（可分批次）

#### **ReferralReward.sol**（推广奖励）
- **功能**：
  - 直推 5%（给直接推荐人）
  - 间推 10%（给推荐人的推荐人）

- **释放/到账机制（需求已变更）**：
  - ✅ 已知：推广奖励仍是“直推5% + 间推10%”，占动态奖励池的 15%
  - ⚠️ 需求变更点：原需求中“**每日形成一个订单，7天线性释放（每天1/7，第7天完成）**”已被修改
  - 📝 目前处理：在合约设计上先预留“可配置释放策略/可切换的记账方式”，等待你确认新规则后再定稿
  - 🔧 需要你确认的新规则字段（后续会落到 `ReferralReward` 的状态/函数设计里）：
    - 是否仍然每日形成“释放订单”？
    - 释放周期（N天）与计时口径（UTC自然日 / 24h滚动）
    - 未领取部分如何处理（累计 / 作废 / 结转）
    - 舍入与尾差处理（每日向下取整，最后一天补齐）
  
- **分配逻辑**：
  ```solidity
  function distribute(uint256 amount) external onlyDistributor {
      // amount = 总奖励池的15%
      
      // 遍历所有有下单的用户
      for (address user in activeUsers) {
          // 1. 直推奖励（5%）
          address referrer = accountManager.getReferrer(user);
          if (referrer != address(0)) {
              uint256 directReward = calculateDirectReward(user, amount * 5 / 15);
              pendingRewards[referrer] += directReward;
          }
          
          // 2. 间推奖励（10%）
          address indirectReferrer = accountManager.getReferrer(referrer);
          if (indirectReferrer != address(0)) {
              uint256 indirectReward = calculateIndirectReward(user, amount * 10 / 15);
              pendingRewards[indirectReferrer] += indirectReward;
          }
      }
  }
  ```

- **状态存储**：
  - `mapping(address => uint256) public pendingRewards` 待提取奖励
  
- **依赖**：`AccountManager`（读取推荐关系）

- **风险点**：
  - 如果推荐层级很深，gas 消耗可能很高
  - 需要防止推荐关系作弊（环形推荐）

#### **PerformanceReward.sol**（小区业绩分配）⭐ 完整等级系统
- **功能**：
  - 按 `(个人小区业绩 × 个人等级加成) / 全网加成后的小区业绩总和 × 50%` 分配

- **释放/到账机制（需求已变更）**：
  - ✅ 已知：小区业绩分配规则与等级加成体系不变，占动态奖励池的 50%
  - ⚠️ 需求变更点：原需求中“**每日形成一个订单，7天线性释放（每天1/7，第7天完成）**”已被修改
  - 📝 目前处理：在合约设计上先预留“可配置释放策略/可切换的记账方式”，等待你确认新规则后再定稿
  - 🔧 需要你确认的新规则字段同上（是否每日订单、周期、计时口径、未领取处理、舍入尾差）
  
  - **等级系统**：⭐ 完整表格
    | 等级 | 未到期订单金额 | 小区业绩加成 | 说明 |
    |------|--------------|------------|------|
    | V0 | 大于0 | 100% | 基础等级 |
    | V1 | ≥1000U | 110% | +10% |
    | V2 | ≥3000U | 120% | +20% |
    | V3 | ≥5000U | 130% | +30% |
    | V4 | ≥7000U | 140% | +40% |
    | V5 | ≥10000U | 150% | +50% |
    | V6 | 管理员设置 | 默认150%（可调）| 特殊身份 |
  
  - **等级判定逻辑**：
    ```solidity
    function updateUserLevel(address user) internal {
        uint256 activeBondAmount = bondCore.getActiveBondAmount(user);
        
        if (activeBondAmount >= 10000e18) {
            userLevel[user] = 5; // V5
        } else if (activeBondAmount >= 7000e18) {
            userLevel[user] = 4; // V4
        } else if (activeBondAmount >= 5000e18) {
            userLevel[user] = 3; // V3
        } else if (activeBondAmount >= 3000e18) {
            userLevel[user] = 2; // V2
        } else if (activeBondAmount >= 1000e18) {
            userLevel[user] = 1; // V1
        } else if (activeBondAmount > 0) {
            userLevel[user] = 0; // V0
        }
    }
    
    function getLevelBonus(address user) public view returns (uint256) {
        uint8 level = userLevel[user];
        
        // V6管理员可调整
        if (level == 6) {
            return v6Bonus; // 默认150%
        }
        
        // V0-V5固定加成
        return 100 + level * 10; // 100%, 110%, 120%, ...150%
    }
    ```
  
  - **小区业绩计算**：
    ```solidity
    // ✅ 新确认口径：分大小区，只看“小区”（不看大区）
    // - 按“直推腿”拆分：每个直推是一条腿，腿内递归包含该直推及其所有下级
    // - 每条腿业绩 = 该腿所有人“未到期订单规模（含复投滚入）”的总和
    // - 大区（bigArea）= 所有腿里最大的那条腿
    // - 小区（smallArea）= 其它腿业绩之和（总腿业绩 - 最大腿业绩）
    //
    // 用于团队奖 50% 分配的“个人小区业绩” = smallArea（大区不参与权重）
    //
    // 备注：历史口径“所有下级总和”仍可保留为 teamPerformanceU，但分配时按 smallAreaU
    //
    // 小区业绩（smallArea）= totalLegU - maxLegU
    function calculateTeamPerformance(address user) public view returns (uint256) {
        uint256 performance = 0;
        
        // 递归累加所有下级的订单金额
        address[] memory directReferrals = accountManager.getDirectReferrals(user);
        for (uint256 i = 0; i < directReferrals.length; i++) {
            // 直推的订单金额
            performance += bondCore.getActiveBondAmount(directReferrals[i]);
            
            // 递归累加间推及更下级
            performance += calculateTeamPerformance(directReferrals[i]);
        }
        
        return performance;
    }
    ```
  
  - **奖励分配公式**：
    ```solidity
    function distribute(uint256 amount) external onlyDistributor {
        // amount = 总奖励池的50%
        
        // 1. 计算全网加成后的业绩总和
        uint256 totalWeightedPerformance = 0;
        for (address user in allUsers) {
            uint256 teamPerf = calculateTeamPerformance(user);
            uint256 bonus = getLevelBonus(user);
            uint256 weighted = teamPerf * bonus / 100;
            
            totalWeightedPerformance += weighted;
            userWeightedPerformance[user] = weighted;
        }
        
        // 2. 按比例分配
        for (address user in allUsers) {
            if (userWeightedPerformance[user] > 0) {
                uint256 userReward = amount * userWeightedPerformance[user] / totalWeightedPerformance;
                pendingRewards[user] += userReward;
            }
        }
    }
    
    // 示例：
    // 小明：小区业绩1000U，等级V2（120%加成）→ 加权1200U
    // 小红：小区业绩500U，等级V1（110%加成）→ 加权550U
    // 总加权：1750U
    // 
    // 奖励池：50U
    // 小明奖励：50U × 1200/1750 = 34.29U
    // 小红奖励：50U × 550/1750 = 15.71U
    ```

- **状态存储**：
  - `mapping(address => uint8) public userLevel` 用户等级
  - `mapping(address => uint256) public teamPerformance` 小区业绩
  - `mapping(address => uint256) public pendingRewards` 待提取奖励
  - `uint256 public v6Bonus` V6等级加成（管理员可调）
  
- **依赖**：
  - `AccountManager`（推荐关系）
  - `BondCore`（未到期订单金额）
  
- **风险点**：
  - ⚠️ **递归查询小区业绩可能 gas 爆炸**
    - 解决方案：离线计算 + Merkle Proof 验证
    - 或者按层级缓存，每天更新一次
  - 等级动态变化（订单到期会降级）
  - V6等级的管理权限滥用

#### **BombPool.sol**（爆破池）⭐ 超复杂机制
- **功能**：
  - **今天下单，影响明天奖池**：今天的复投5%累积到明天的爆破池
  - **每日只分配80%**：剩余20%留到下一期（持续累积）
  - **3种分配规则**（基于80%可分配金额）：
    1. 14:00爆破：40%（最后10个入金地址，按金额加权）
    2. 18:00爆破：40%（最后10个入金地址，按金额加权）
    3. 时间奖励：20%（06:00-24:00，每累积1000U拿时间段奖励）
  
  - **规则1：14:00爆破**（40%奖池）⭐ 用户触发机制
    ```solidity
    // ⭐ 任何人都可以调用，第一个触发成功的人获得奖励
    // 每日14:00（UTC时区？需确认），查看最后10个下单用户
    function distribute2pm() external {
        uint256 today = block.timestamp / 1 days;
        uint256 currentTime = block.timestamp % 1 days;
        
        // 1. 检查时间和状态
        require(currentTime >= 14 hours, "Not 14:00 yet");
        require(!bomb2pmTriggered[today], "Already triggered today");
        require(todayPool > 0, "Pool is empty");
        
        // 2. 获取最后10个下单地址
        address[10] memory last10 = getLast10Addresses();
        
        // 3. 计算总金额
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < 10; i++) {
            if (last10[i] != address(0)) {
                totalAmount += lastBondAmounts[last10[i]];
            }
        }
        
        // 4. 按金额加权分配40%
        uint256 reward40Percent = todayPool * 80 / 100 * 40 / 100;  // 实际是32%
        for (uint256 i = 0; i < 10; i++) {
            if (last10[i] != address(0)) {
                uint256 userReward = reward40Percent * lastBondAmounts[last10[i]] / totalAmount;
                pendingRewards[last10[i]] += userReward;
            }
        }
        
        // 5. ⭐⭐⭐ 给触发者奖励（激励机制）
        uint256 triggerReward = todayPool * triggerRewardRate / 10000;
        pendingRewards[msg.sender] += triggerReward;
        
        // 6. 标记今天已触发
        bomb2pmTriggered[today] = true;
        
        emit Bomb2pmTriggered(msg.sender, reward40Percent, triggerReward);
    }
    
    // 示例：
    // 今日奖池：500U
    // 可分配：500U × 80% = 400U
    // 14:00爆破奖励：400U × 40% = 160U
    // 触发者奖励：500U × 0.5% = 2.5U ⭐
    //
    // 最后10单：
    //   用户A：1000U（13:59:50）
    //   用户B：500U（13:59:30）
    //   用户C：300U（13:58:00）
    //   ...
    //   总计：5000U
    //
    // 分配：
    //   用户A：160U × 1000/5000 = 32U
    //   用户B：160U × 500/5000 = 16U
    //   用户C：160U × 300/5000 = 9.6U
    //   触发者（用户D）：2.5U（额外奖励）⭐
    //
    // 用户D触发动机：
    //   - Gas费：~$1.5
    //   - 获得：2.5U（假设1U = $1，即$2.5）
    //   - 净收益：$2.5 - $1.5 = $1（如果奖池小）
    //   - 或者：$25 - $1.5 = $23.5（如果奖池大，2.5U = $25）
    //   - 结论：奖池越大，触发动力越强 ✅
    ```
  
  - **规则2：18:00爆破**（40%奖池）⭐ 用户触发机制
    ```solidity
    // 逻辑与14:00相同，只是时间改为18:00
    function distribute6pm() external {
        uint256 today = block.timestamp / 1 days;
        uint256 currentTime = block.timestamp % 1 days;
        
        require(currentTime >= 18 hours, "Not 18:00 yet");
        require(!bomb6pmTriggered[today], "Already triggered today");
        require(todayPool > 0, "Pool is empty");
        
        // 获取最后10个下单地址（可能与14:00不同）
        address[10] memory last10 = getLast10Addresses();
        
        // 按金额加权分配另外40%
        uint256 totalAmount = 0;
        for (uint256 i = 0; i < 10; i++) {
            if (last10[i] != address(0)) {
                totalAmount += lastBondAmounts[last10[i]];
            }
        }
        
        uint256 reward40Percent = todayPool * 80 / 100 * 40 / 100;
        for (uint256 i = 0; i < 10; i++) {
            if (last10[i] != address(0)) {
                uint256 userReward = reward40Percent * lastBondAmounts[last10[i]] / totalAmount;
                pendingRewards[last10[i]] += userReward;
            }
        }
        
        // ⭐ 给触发者奖励
        uint256 triggerReward = todayPool * triggerRewardRate / 10000;
        pendingRewards[msg.sender] += triggerReward;
        
        bomb6pmTriggered[today] = true;
        
        emit Bomb6pmTriggered(msg.sender, reward40Percent, triggerReward);
    }
    ```
  
  - **规则3：时间奖励**（20%奖池，06:00-24:00）
    ```solidity
    // 时间奖励池：todayPool × 80% × 20% = todayPool × 16%
    // 分配时间：06:00-24:00（18小时 = 1080分钟）
    // 每分钟奖励：(todayPool × 16%) / 1080分钟
    
    // 规则：每累积1000U订单，领取累积的时间奖励
    
    uint256 public minuteRewardPool;      // 时间奖励池
    uint256 public accumulatedAmount;     // 当前累积金额
    uint256 public lastClaimTime;         // 上次领取时间
    address public currentHolder;         // 当前持有者
    
    function onBondCreated(address user, uint256 amount) external onlyBondCore {
        uint256 currentTime = block.timestamp;
        uint256 todayStart = currentTime / 1 days * 1 days;
        uint256 sixAM = todayStart + 6 hours;
        uint256 midnight = todayStart + 24 hours;
        
        // 只在06:00-24:00期间累积
        if (currentTime >= sixAM && currentTime < midnight) {
            accumulatedAmount += amount;
            
            // 累积满1000U，触发领取
            if (accumulatedAmount >= 1000e18) {
                // 当前持有者领取时间奖励
                if (currentHolder != address(0)) {
                    uint256 minutes = (currentTime - lastClaimTime) / 60;
                    uint256 minuteReward = minuteRewardPool / 1080;  // 每分钟奖励
                    uint256 reward = minuteReward * minutes;
                    
                    pendingRewards[currentHolder] += reward;
                }
                
                // 更新持有者
                currentHolder = user;
                lastClaimTime = currentTime;
                accumulatedAmount = 0;  // 重置累积（超过1000U的部分不计入）
            }
        }
        
        // 24:00后第一单，拿剩余所有时间奖励
        if (currentTime >= midnight && !midnightBonusClaimed[today]) {
            if (currentHolder != address(0)) {
                // 计算剩余时间奖励
                uint256 remainingReward = minuteRewardPool - claimedMinuteReward;
                pendingRewards[user] += remainingReward;
            }
            midnightBonusClaimed[today] = true;
        }
    }
    
    // 示例：
    // 今日奖池：500U
    // 时间奖励池：500U × 80% × 20% = 80U
    // 每分钟奖励：80U / 1080分钟 ≈ 0.074U/分钟
    //
    // 06:00：开始累积，累积金额0U
    // 08:30：用户A下单1000U → 累积满1000U ✅
    //   → 用户A成为持有者
    //   → 领取时间：06:00-08:30 = 150分钟
    //   → 领取奖励：0.074U × 150 = 11.1U
    //
    // 10:15：用户B下单500U（累积500U）
    // 12:00：用户C下单600U（累积1100U ✅）
    //   → 用户A领取时间：08:30-12:00 = 210分钟
    //   → 用户A领取奖励：0.074U × 210 = 15.54U
    //   → 用户C成为新持有者
    //
    // 24:00：时间截止
    // 00:30（次日）：用户Z下单100U
    //   → 用户Z拿剩余所有时间奖励：例如42U
    ```

- **状态存储**：
  ```solidity
  // 奖池管理
  uint256 public todayPool;              // 今日奖池总额
  uint256 public tomorrowPool;           // 明天奖池累积
  mapping(uint256 => bool) public bomb2pmTriggered;  // 14:00爆破已触发
  mapping(uint256 => bool) public bomb6pmTriggered;  // 18:00爆破已触发
  mapping(uint256 => bool) public midnightBonusClaimed; // 24:00奖励已领取
  
  // ⭐ 用户触发激励
  uint256 public triggerRewardRate = 50;  // 触发奖励比例（0.5% = 50/10000）
  
  // 最后10个地址队列（Ring Buffer）
  address[10] public last10Addresses;
  mapping(address => uint256) public lastBondAmounts;
  uint256 public last10Index;            // 队列当前索引
  
  // 时间奖励
  uint256 public minuteRewardPool;       // 时间奖励池
  uint256 public accumulatedAmount;      // 当前累积金额
  uint256 public lastClaimTime;          // 上次领取时间
  address public currentHolder;          // 当前持有者
  uint256 public claimedMinuteReward;    // 已领取的时间奖励
  
  // 待提取奖励
  mapping(address => uint256) public pendingRewards;
  
  // ⭐ 辅助查询函数（供前端使用）
  function canTrigger2pm() external view returns (bool) {
      uint256 today = block.timestamp / 1 days;
      uint256 currentTime = block.timestamp % 1 days;
      return !bomb2pmTriggered[today] && currentTime >= 14 hours && todayPool > 0;
  }
  
  function canTrigger6pm() external view returns (bool) {
      uint256 today = block.timestamp / 1 days;
      uint256 currentTime = block.timestamp % 1 days;
      return !bomb6pmTriggered[today] && currentTime >= 18 hours && todayPool > 0;
  }
  
  function getTriggerReward() external view returns (uint256) {
      return todayPool * triggerRewardRate / 10000;
  }
  ```

- **依赖**：
  - `BondCore`（订单下单时通知）
  - `RewardDistributor`（接收爆破池累积）

- **⭐ 用户触发机制说明**：
  
  **核心概念**：
  - 智能合约不能自己执行，必须有人（EOA或合约）发起交易来调用
  - 14:00和18:00爆破需要有人主动调用`distribute2pm()`/`distribute6pm()`
  - 第一个成功调用的人获得触发奖励（默认0.5%奖池）
  
  **触发流程**：
  ```
  1. 用户在前端看到"可触发"提示（14:00到了）
  2. 用户点击"触发爆破"按钮
  3. 前端调用：bombPool.distribute2pm()
  4. 合约检查：
     - ✅ 时间 >= 14:00
     - ✅ 今天还没触发过
     - ✅ 奖池有余额
  5. 合约执行：
     - 分配40%奖池给最后10个地址
     - 给触发者0.5%奖池作为奖励
  6. 触发者收益：~$1-50（取决于奖池大小）
  7. Gas成本：~$1-2
  ```
  
  **前端实现要点**：
  ```typescript
  // 1. 定时检查（每秒）
  const canTrigger = await bombPool.canTrigger2pm();
  
  // 2. 显示倒计时和奖励
  const reward = await bombPool.getTriggerReward();
  // "14:00爆破倒计时：2分30秒，触发奖励：5.2 LCV"
  
  // 3. 触发按钮
  <button onClick={() => bombPool.distribute2pm()}>
    🔥 立即触发（先到先得）
  </button>
  ```
  
  **激励机制设计**：
  - 默认奖励：0.5%奖池（triggerRewardRate = 50）
  - 可调整：管理员可以根据Gas价格调整比例
  - 动态激励（可选）：
    ```solidity
    // 前5分钟：0.5%
    // 5-30分钟：0.3%
    // 30分钟后：0.1%
    // 鼓励用户尽早触发
    ```
  
  **兜底方案**：
  - 如果14:30还没人触发，项目方Bot自动触发
  - Bot脚本：
    ```javascript
    cron.schedule('30 14 * * *', async () => {
      const triggered = await bombPool.bomb2pmTriggered(today);
      if (!triggered) {
        await bombPool.distribute2pm();  // 项目方兜底
      }
    });
    ```

- **风险点**：
  - ⚠️ **时区问题**：14:00、18:00、06:00-24:00是指哪个时区？（建议UTC）
  - ⚠️ **最后10个地址维护**：需要用Ring Buffer高效更新
  - ⚠️ **24:00后第一单判断**：需要精确判断是否是次日第一单
  - ⚠️ **时间奖励精度**：每分钟0.074U，需要高精度计算
  - ⚠️ **累积1000U的定义**：是单笔1000U还是累计1000U？（建议累计）
  - ⚠️ **gas优化**：14:00和18:00爆破需要遍历10个地址，gas消耗较高
  - ⚠️ **抢跑竞争**：多人同时触发会造成gas war（只有第一个成功）
  - ⚠️ **无人触发**：如果奖励太小，可能没人愿意触发（需要项目方Bot兜底）

---

### 2.6 Liquidity 层

#### **LiquidityManager.sol**（流动性管理）
- **功能**：
  - **存入 LP**：`depositLP(uint256 amount)` 项目方存入 LCV-EPH LP Token
  - **取出 LP**：`withdrawLP(uint256 amount)` 管理员取出
  - **应急撤 LP**：`removeLPForReward(uint256 amountLCV)` 当交互合约 LCV 不足时，撤 LP 获取 LCV
    - 移除对应数量的 LP
    - LCV 部分转到 `InteractionContract` 用于发奖
    - EPH 部分打到国库
- **状态存储**：
  - `uint256 lpBalance` 存入的 LP Token 数量
  - `address v2Pair` LCV-EPH Pair 地址
- **依赖**：
  - Pancake v2 `Router`（removeLiquidity）
  - `InteractionContract`（接收 LCV）
- **风险点**：
  - 撤 LP 会降低流动性，影响价格
  - 需要确保 LP Token 授权给合约

---

### 2.7 Interaction 层 ⭐ 完整资金流转与控价机制

#### **InteractionContract.sol**（全局资金池管理）⭐ 完整设计
- **功能**：⭐ 核心资金池，负责所有EPH/LCV的流入流出

  - **1. 接收用户入金/复投（90% / 10%分配）**：
    ```solidity
    // 用户下单/复投时调用（由UserWallet调用）
    function receiveEPH(uint256 amount, address from) external onlyUserWallet {
        // 分配比例（管理员可调）
        uint256 toTreasury = amount * treasuryRatio / 100;  // 默认10%
        uint256 toPool = amount - toTreasury;                // 默认90%
        
        // 转账
        ephToken.transferFrom(from, address(this), toPool);  // 90%留合约
        ephToken.transferFrom(from, treasury, toTreasury);   // 10%打国库
        
        // 更新余额
        ephBalance += toPool;
        
        emit EPHReceived(from, amount, toPool, toTreasury);
    }
    
    // 管理员调整分配比例
    function setTreasuryRatio(uint256 _ratio) external onlyAdmin {
        require(_ratio <= 20, "Max 20%");  // 最多20%给国库
        treasuryRatio = _ratio;
    }
    ```
  
  - **2. 用户提现（本金+利息）**：
    ```solidity
    // BondCore调用，给用户发放本金/利息
    function transferEPH(address to, uint256 amount) external onlyBondCore {
        require(ephBalance >= amount, "Insufficient EPH balance");
        
        ephToken.transfer(to, amount);
        ephBalance -= amount;
        
        emit EPHTransferred(to, amount, ephBalance);
    }
    
    // 如果余额不足：
    // - 用户提现失败 ❌
    // - 需要项目方调用 depositEPH() 充值
    ```
  
  - **3. 每日买LCV（核心控价逻辑）**：⭐ 最复杂
    ```solidity
    function buyLCV(uint256 amountU) external onlyRewardDistributor returns (uint256 lcvAmount) {
        // 1. 检查是否到了触发时间（第二天0点后）
        uint256 today = block.timestamp / 1 days;
        require(today > lastBuyDay, "Already bought today");
        lastBuyDay = today;
        
        // 2. 计算需要多少EPH
        uint256 ephPrice = priceOracle.getEPHPriceUSDT();  // 例如：0.1 USDT/EPH
        uint256 ephNeeded = amountU * 1e18 / ephPrice;     // 例如：1000U / 0.1 = 10000 EPH
        
        require(ephBalance >= ephNeeded, "Insufficient EPH");
        
        // 3. ⭐ 控价检查：LCV价格涨幅
        uint256 currentPrice = priceOracle.getLCVPriceEPH();  // 当前LCV/EPH价格
        uint256 yesterdayPrice = lastLCVPrice;                 // 昨日价格
        
        // 计算涨幅
        uint256 priceIncrease = 0;
        if (currentPrice > yesterdayPrice) {
            priceIncrease = (currentPrice - yesterdayPrice) * 100 / yesterdayPrice;
        }
        
        // 场景A：涨幅 ≤ 5%（正常购买）
        if (priceIncrease <= 5) {
            // 直接用全部EPH买LCV
            lcvAmount = _swapEPHForLCV(ephNeeded);
            
            // 更新昨日价格
            lastLCVPrice = priceOracle.getLCVPriceEPH();
            
            return lcvAmount;
        }
        
        // 场景B：涨幅 > 5%（触发控价）⭐
        else {
            // 计算5%涨幅对应的价格
            uint256 maxAllowedPrice = yesterdayPrice * 105 / 100;
            
            // 模拟买入，计算买到5%涨幅需要多少EPH
            (uint256 ephToUse, uint256 lcvBought) = _simulateBuyTo5Percent(ephNeeded, maxAllowedPrice);
            
            // 实际买入
            uint256 actualLCV = _swapEPHForLCV(ephToUse);
            
            // 多余的EPH打到国库
            uint256 excessEPH = ephNeeded - ephToUse;
            if (excessEPH > 0) {
                ephToken.transfer(treasury, excessEPH);
                ephBalance -= excessEPH;
            }
            
            // 不足的LCV从预存池补
            uint256 lcvNeeded = amountU * 1e18 / maxAllowedPrice;  // 按5%涨幅计算需要的LCV
            uint256 lcvShortage = lcvNeeded - actualLCV;
            
            if (lcvShortage > 0) {
                // 从预存池扣除
                require(lcvReserve >= lcvShortage, "LCV reserve insufficient");
                lcvReserve -= lcvShortage;
                
                // 如果预存池也不够，撤LP
                if (lcvReserve < 100000e18) {  // 低于10万LCV时触发撤LP
                    _withdrawLP(lcvShortage);
                }
            }
            
            // 更新昨日价格（锁定在5%涨幅）
            lastLCVPrice = maxAllowedPrice;
            
            return lcvNeeded;  // 返回总LCV（实际买到的 + 预存池补的）
        }
    }
    
    // 模拟买入到5%涨幅（AMM曲线计算）
    function _simulateBuyTo5Percent(uint256 maxEPH, uint256 targetPrice) 
        internal view returns (uint256 ephToUse, uint256 lcvAmount) 
    {
        // 读取Pancake v2 Pair储备量
        (uint256 reserveLCV, uint256 reserveEPH) = _getReserves();
        
        // 根据恒定乘积公式计算：x * y = k
        // 买入后的价格 = reserveEPH / reserveLCV
        // 目标：(reserveEPH + ephIn) / (reserveLCV - lcvOut) = targetPrice
        
        // 二分查找最优买入量
        uint256 left = 0;
        uint256 right = maxEPH;
        
        while (right - left > 1e15) {  // 精度0.001 EPH
            uint256 mid = (left + right) / 2;
            uint256 lcvOut = _getAmountOut(mid, reserveEPH, reserveLCV);
            uint256 newPrice = (reserveEPH + mid) * 1e18 / (reserveLCV - lcvOut);
            
            if (newPrice <= targetPrice) {
                left = mid;
                lcvAmount = lcvOut;
            } else {
                right = mid;
            }
        }
        
        ephToUse = left;
    }
    
    // 实际执行swap
    function _swapEPHForLCV(uint256 ephAmount) internal returns (uint256 lcvAmount) {
        address[] memory path = new address[](2);
        path[0] = address(ephToken);
        path[1] = address(lcvToken);
        
        uint256[] memory amounts = pancakeRouter.swapExactTokensForTokens(
            ephAmount,
            0,  // amountOutMin = 0（已在控价逻辑中控制）
            path,
            address(this),
            block.timestamp + 300
        );
        
        lcvAmount = amounts[1];
        ephBalance -= ephAmount;
    }
    
    // 撤LP获取LCV（兜底方案）
    function _withdrawLP(uint256 lcvNeeded) internal {
        // 调用LiquidityManager撤LP
        (uint256 lcvGot, uint256 ephGot) = liquidityManager.removeLPForReward(lcvNeeded);
        
        // LCV补充预存池
        lcvReserve += lcvGot;
        
        // EPH打到国库
        ephToken.transfer(treasury, ephGot);
        
        emit LPWithdrawn(lcvNeeded, lcvGot, ephGot);
    }
    ```
  
  - **4. 项目方充值接口**：
    ```solidity
    // 充值EPH（补充资金池）
    function depositEPH(uint256 amount) external onlyAdmin {
        ephToken.transferFrom(msg.sender, address(this), amount);
        ephBalance += amount;
        emit EPHDeposited(msg.sender, amount);
    }
    
    // 充值LCV（补充预存池）
    function depositLCV(uint256 amount) external onlyAdmin {
        lcvToken.transferFrom(msg.sender, address(this), amount);
        lcvReserve += amount;
        emit LCVDeposited(msg.sender, amount);
    }
    ```

- **状态存储**：
  ```solidity
  // 资金池
  uint256 public ephBalance;          // EPH 资金池余额
  uint256 public lcvReserve;          // LCV 预存池余额（初始100万）
  
  // 控价相关
  uint256 public lastLCVPrice;        // 昨日 LCV 价格（EPH计价）
  uint256 public lastBuyDay;          // 上次买 LCV 的日期
  uint256 public priceIncreaseLimit;  // 价格涨幅限制（默认5%）
  
  // 分配比例
  uint256 public treasuryRatio;       // 国库分成比例（默认10%）
  
  // 合约地址
  address public treasury;            // 国库地址
  address public liquidityManager;    // LP管理合约
  address public priceOracle;         // 价格预言机
  address public pancakeRouter;       // Pancake v2 Router
  ```

- **依赖**：
  - `EPHToken` / `LCVToken`
  - `PriceOracle`（控价判断）
  - `LiquidityManager`（应急撤 LP）
  - `Treasury`（接收分成）
  - Pancake v2 `Router`（swap）

- **风险点**：
  - ⚠️ **EPH余额不足**：用户提现失败，需项目方及时充值
  - ⚠️ **控价计算精度**：5%涨幅的计算需要精确（AMM曲线模拟）
  - ⚠️ **LCV预存池耗尽**：需要撤LP，降低流动性
  - ⚠️ **LP用完**：无法兑付，项目崩盘 ⚠️
  - ⚠️ **价格操纵**：需要防止闪电贷攻击（建议用TWAP）
  - ⚠️ **资金池平衡**：90%入 vs 100%出，需要持续的新资金流入

---

### 2.8 辅助模块

#### **PriceOracle.sol**（价格查询）
- **功能**：
  - 从 Pancake v2 Pair 读取 `getReserves()`
  - 计算 `LCV/EPH` 实时价（spot price）
  - ⭐ 从 Pancake v3 Pool 读取 EPH/USDT 价格（用于债券 U 计价）
  - 提供安全的价格查询接口（防止 flash loan 攻击：可选 TWAP）
  - **供 UserWallet 使用**：查询 LCV 获得时的成本价、卖出时的当前价
  - **供 BondCore 使用**：查询 EPH/USDT 价格，计算债券 U 计价
- **核心接口**：
  ```solidity
  // 查询 LCV 价格（EPH 计价）
  function getLCVPriceEPH() external view returns (uint256);
  
  // 查询 LCV 价格（USDT 计价）= getLCVPriceEPH() * getEPHPriceUSDT()
  function getLCVPriceUSDT() external view returns (uint256);
  
  // ⭐ 查询 EPH 价格（USDT 计价，从 v3 池读取）
  function getEPHPriceUSDT() external view returns (uint256);
  ```
- **状态存储**：
  - `address pairLCVEPH` LCV-EPH Pair 地址（v2）
  - `address poolEPHUSDT` ⭐ EPH-USDT Pool 地址（v3）
- **依赖**：
  - Pancake v2 接口（`IUniswapV2Pair`）
  - Pancake v3 接口（`IUniswapV3Pool`，读取 `slot0`）
- **风险点**：
  - Spot price 容易被操纵（建议用 TWAP 或 Chainlink 预言机）
  - v3 价格查询需要读取 slot0（更复杂，需处理 tick → price 转换）
  - EPH-USDT 池流动性不足时，价格可能不准确

#### **Treasury.sol**（国库地址）
- **功能**：
  - 接收入金 10%、控价剩余 EPH、撤 LP 的 EPH
  - 多签或 Timelock（防止单点风险）
- **依赖**：无

#### **AccessControl.sol**（权限管理）
- **功能**：
  - **Owner**：最高权限（转移所有权、升级合约）
  - **Operator**：操作权限（触发每日买盘、调整参数）
  - **管理员**：业务权限（设置白名单、修改账号、调整等级加成）
- **依赖**：无

---

## 三、开发顺序（分 5 个阶段，按依赖关系）⭐ 更新

### **阶段 0：UserWallet 层（最优先）⭐ 新增**
1. **UserWallet.sol**（3 天）⚠️ 核心资金管理
   - 实现 EIP1167 初始化防护
   - DAPP 来源记账与盈利税计算
   - 授权合约管理
2. **UserWalletFactory.sol**（2 天）
   - EIP1167 Clone 实现
   - CREATE2 地址预测
   - 批量创建接口
3. **单元测试**（2 天）
   - UserWallet 隔离性测试
   - 来源记账准确性测试
   - EIP1167 Clone 批量测试

**里程碑 0**：UserWallet 层完成，为后续所有模块提供资金管理基础。

---

### **阶段 1：基础层（无依赖）**
4. **EPHToken**（1 天）
5. **AccessControl**（1 天）
6. **AccountManager**（2 天）⭐ 调整：集成 UserWalletFactory
   - 账号注册时自动创建 UserWallet
   - 账号修改时转移 UserWallet 所有权
   - 不再管理节点份数（移到 NodeManager）
7. **NodeManager**（3 天）⭐ 新增
   - 节点购买与配置管理
   - 税收分配算法（加权）
   - 奖励提取机制
   - 历史数据同步接口

**里程碑 1**：完成基础代币、账号系统、节点管理，编写单元测试。

---

### **阶段 2：债券层 + 价格层**
8. **BondPackages**（1 天）
9. **BondRelease**（5 天）⚠️ 复杂度最高
   - 实现 3 种套餐释放公式
   - 单元测试覆盖所有边界（准时/延迟/不复投）
10. **PriceOracle**（2 天）
11. **Treasury**（0.5 天）

**里程碑 2**：债券公式库完成，可独立测试释放逻辑。

---

### **阶段 3：交互合约 + 流动性层**
12. **InteractionContract**（3 天）⭐ 简化：不再记录用户余额
    - 全局 EPH/LCV 资金池管理
    - 每日买 LCV + 控价机制
    - 提供 transferEPH 接口给 BondCore
13. **LiquidityManager**（2 天）
14. **BondCore**（5 天）⚠️ 复杂度高
    - 订单管理、复投触发
    - 调用 `BondRelease` 计算释放
    - 集成 `UserWallet` 扣款/发放

**里程碑 3**：债券下单、复投、提现流程跑通，资金流转闭环。

---

### **阶段 4：动态收益层 + LCV 代币**
15. **LCVToken**（4 天）⭐ 集成 NodeManager
    - 买卖税（3%/23%）→ 转给 NodeManager
    - 调用 `UserWallet.calculateProfitTax()` 获取盈利税
    - 集成 `UserWalletFactory` 验证钱包
    - 销毁机制（20% 到黑洞）
16. **ReferralReward**（2 天）
17. **PerformanceReward**（5 天）⚠️ 小区业绩递归计算
18. **BombPool**（4 天）⚠️ 3 种规则，时间判断复杂
19. **RewardDistributor**（3 天）⭐ 调整：发奖到 UserWallet
    - 集成所有奖励模块（移除 NodeReward）
    - 第二天触发机制
    - 批量调用 `UserWallet.receiveReward()`

**里程碑 4**：完整系统集成完成，动态奖励发放跑通。

---

## 四、关键风险点与解决方案 ⭐ 更新

### 4.1 **UserWallet 层风险（新增）**
1. **EIP1167 初始化漏洞**
   - **风险**：代理合约可能被重复初始化
   - **方案**：
     - 用 `initialized` bool 变量 + `initializer` modifier 防护
     - 测试覆盖：尝试重复初始化、前端运行初始化
2. **授权合约管理**
   - **风险**：恶意合约伪装成 BondCore/RewardDistributor
   - **方案**：
     - 白名单机制：只允许已授权合约操作
     - 管理员可动态添加/移除授权合约
     - 事件日志记录所有授权变更
3. **盈利税计算精度**
   - **风险**：DAPP 来源成本均价计算可能除零/溢出
   - **方案**：
     - 用 WAD (1e18) 定点数
     - 防除零检查：`if (dappAmount == 0) return 0;`
     - 单元测试覆盖极端情况（成本为 0、价格暴跌）
4. **Gas 优化**
   - **风险**：每次调用 UserWallet 增加 ~2-3k gas
   - **方案**：
     - 权衡"清晰架构"与"gas 成本"
     - 批量操作时用循环 `delegatecall`
     - 关键路径缓存查询结果

### 4.2 **复杂度最高的 3 个模块**
1. **BondRelease**（债券释放公式）
   - **风险**：公式极其复杂，延迟复投、多阶段计算容易出错
   - **方案**：
     - 用 Excel/Python 先建模验证公式
     - 单元测试覆盖 20+ 场景（准时/延迟 1/2/3 天/不复投）
     - 定点数精度处理（避免浮点数）
2. **PerformanceReward**（小区业绩分配）
   - **风险**：递归查询小区业绩可能 gas 爆炸
   - **方案**：
     - **离线计算 + 链上验证**：后端计算业绩树，链上只验证 Merkle Proof
     - 或**分层缓存**：每次下单/复投时更新上级的业绩缓存（向上 3 层）
3. **BombPool**（爆破池）
   - **风险**：时间判断复杂（2 点/6 点/每分钟），最后 10 个地址维护
   - **方案**：
     - 用事件日志辅助查询（不依赖链上队列）
     - 分钟奖励改为"每 1000U 订单触发"而非"每分钟轮询"

### 4.3 **资金安全 ⭐ 更新**
- **UserWallet 资金隔离**：
  - 每个用户独立钱包，防止混币风险
  - 只有 owner + 授权合约可操作
- **InteractionContract 余额不足**：
  - 提现失败时需明确提示
  - 撤 LP 是最后手段，需多重审批
- **控价机制被绕过**：
  - 用 TWAP 代替 spot price
  - 限制单次买入量上限
- **盈利税计算错误**：
  - UserWallet 内精确记录 DAPP 来源成本
  - 防止用户通过转账绕过来源标记（LCVToken 检查 from 是否为合法 UserWallet）

### 4.4 **Gas 优化 ⭐ 更新**
- **EIP1167 部署成本**：~50k gas/用户（节省 90%+）
- **小区业绩递归查询**：离线计算 + Merkle Proof
- **每日释放计算**：缓存已计算结果，避免重复计算
- **事件替代存储**：用 `event` 记录历史数据，减少链上存储
- **批量发奖优化**：RewardDistributor 分批次调用 `UserWallet.receiveReward()`

### 4.5 **时间依赖**
- **统一时区**：所有时间戳用 UTC（block.timestamp）
- **跨天判断**：用 `block.timestamp / 1 days` 而非绝对时间
- **时间锁风险**：下单冷却、每日触发都需防止时间操纵

---

## 五、测试策略 ⭐ 更新

### 5.1 **单元测试（Foundry Test）**
- **每个模块独立测试**：
  - `UserWallet.t.sol`：⭐ 新增
    - 初始化防护（重复初始化）
    - 授权合约管理
    - DAPP 来源记账准确性
    - 盈利税计算（DAPP 来源 vs 其他来源）
    - 余额隔离（用户 A 不能操作用户 B 的 wallet）
  - `UserWalletFactory.t.sol`：⭐ 新增
    - 批量创建 UserWallet（100/1000 个）gas 测试
    - CREATE2 地址预测准确性
    - 防止重复创建
  - `NodeManager.t.sol`：⭐ 新增
    - 节点购买流程（大/小节点）
    - 税收分配算法（加权准确性）
    - 奖励提取机制
    - 历史数据同步（批量导入）
    - 防止凭空创建节点
  - `BondRelease.t.sol`：覆盖 20+ 场景
  - `LCVToken.t.sol`：⭐ 更新
    - 税收分配（3%/23%）→ NodeManager
    - 盈利税（调用 UserWallet）
    - 白名单免税
    - 销毁机制（20% 到黑洞）
  - `PerformanceReward.t.sol`：等级升降、业绩分配
- **Mock 依赖**：
  - `MockPair`（模拟 v2 Pair）
  - `MockOracle`（固定价格）
  - `MockTime`（控制时间流逝）
  - `MockUserWallet`（模拟用户钱包行为）

### 5.2 **集成测试（End-to-End）⭐ 更新**
- **完整流程**：
  1. 部署所有合约
  2. 用户注册 → **自动创建 UserWallet**
  3. 用户购买节点 → **EPH 扣款 → 记录份数**
  4. 用户下单 → **从 UserWallet 扣款 → 90% 留 UserWallet，10% 打国库**
  5. 其他用户买入 LCV → **触发买税 3% → NodeManager 分配奖励**
  6. 用户复投 → **触发动态奖励 → 发奖到 UserWallet（标记 DAPP 来源）**
  7. 用户提现节点奖励 → **从 NodeManager claim → 打到 UserWallet**
  8. 用户卖出 LCV → **触发卖税 3% + 盈利税 → NodeManager + InteractionContract**
  9. 验证：资金流转、税收分配、奖励发放、DAPP 来源记账、节点分红
- **极端场景**：
  - UserWallet 余额不足
  - InteractionContract 余额不足
  - 价格暴涨（控价机制）
  - 大量用户同时复投（gas 消耗）
  - 节点持有者很多（1000+）时的税收分配 gas
- **资金守恒验证**：
  - 全局 EPH 总量 = 所有 UserWallet EPH + InteractionContract EPH + 国库 EPH + 用户 EOA EPH + NodeManager 奖励池
  - 全局 LCV 总量 = 2100 万 - 销毁量（黑洞余额）
  - 节点购买款 = 国库 EPH 增加量

### 5.3 **审计前准备**
- **Slither / Mythril**：静态分析
- **Echidna / Foundry Invariant**：模糊测试
- **审计重点**：
  - **UserWallet 权限隔离**：⭐ 新增
    - 只有 owner + 授权合约可操作
    - 初始化防护
    - 盈利税计算精度
  - **NodeManager 税收分配**：⭐ 新增
    - 加权算法准确性
    - 防止凭空创建节点
    - 历史数据同步安全性
  - 资金流转闭环
  - 权限控制
  - 重入攻击
  - 整数溢出

---

## 六、部署与升级策略 ⭐ 更新

### 6.1 **部署顺序**
1. **基础层**：EPHToken、AccessControl、Treasury
2. **外部依赖**：⭐ 新增
   - 在 Pancake v3 手动创建 EPH-USDT 池
   - 添加初始流动性（例如：100 万 EPH + 10 万 USDT）
   - 设置费率档（建议：0.25%）
   - 获得 NFT 头寸 ID，妥善保管
3. **UserWallet 层**：
   - UserWallet（实现合约）
   - UserWalletFactory
4. **账号层**：AccountManager（集成 UserWalletFactory，导入历史账号并创建 UserWallet）
5. **节点层**：NodeManager（导入历史节点数据）
6. **价格层**：PriceOracle（配置 EPH-USDT 池地址）
7. **债券层**：BondPackages → BondRelease（库） → BondCore
8. **交互层**：InteractionContract（充值初始 EPH/LCV）
9. **流动性层**：
   - 手动在 Pancake v2 创建 LCV-EPH Pair
   - 添加初始流动性（2000 万 LCV + 对应 EPH）
   - LiquidityManager（存入 LP，可选）
10. **奖励层**：所有 Reward 模块 → RewardDistributor
11. **代币层**：LCVToken（最后部署，依赖所有地址）

### 6.2 **可升级性 ⭐ 更新**
- **方案 1（推荐）**：`TransparentUpgradeableProxy` 或 `UUPS Proxy`
  - **关键合约（可升级）**：
    - ⭐ `UserWallet`（UUPS Proxy，逻辑升级但保留用户数据）
    - `InteractionContract`
    - `BondCore`
    - `RewardDistributor`
  - **安全合约（不可升级）**：
    - `EPHToken`
    - `LCVToken`
    - `AccountManager`
- **方案 2**：多签 + Timelock
  - 重大参数调整需多签批准 + 24 小时延迟
  - UserWallet 授权合约变更需多签
- **UserWallet 升级策略**：
  - 使用 UUPS（而非纯 EIP1167）允许逻辑升级
  - 升级时需确保 storage layout 兼容
  - 老 UserWallet 可继续使用（向后兼容）

---

## 七、开发资源估算 ⭐ 更新

### 7.1 **开发时间**
- **阶段 0（UserWallet 层）**：⭐ 7 天
- **阶段 1**：7 天（新增 NodeManager 3 天）
- **阶段 2**：8.5 天
- **阶段 3**：10 天
- **阶段 4**：20 天（LCVToken 增加到 4 天，移除 NodeReward 2 天）
- **集成测试 + 调试**：12 天（增加 NodeManager 集成测试）
- **审计 + 修复**：15 天
- **总计**：约 **79.5 个工作日（约 4 个月）**

### 7.2 **团队配置**
- **Solidity 开发**：2 人（负责核心合约）
- **测试工程师**：1 人（单元测试 + 集成测试）
- **前端对接**：1 人（合约接口封装，重点：UserWallet 交互）
- **项目经理**：1 人（需求澄清 + 进度管理）

---

## 八、资金流转图（UserWallet 方案）⭐ 更新

### 8.1 法币购买节点流程（微信/支付宝支付）⭐ 新增

```
用户通过法币购买节点（例如：微信支付 1000 CNY 买大节点）

1. 前端用户选择"微信支付" + 购买 1 份大节点
   ↓
2. 前端调用项目方后台 API：createFiatOrder(user, nodeType=BIG, shares=1)
   ↓
3. 后台生成订单：
   - 订单号：ORDER_20251213_001
   - 用户地址：0xabc...
   - 商品：大节点 1 份
   - 法币金额：1000 CNY（项目方定价）
   - 状态：待支付
   ↓
4. 后台调用第三方支付 API（微信支付）：
   - 生成支付二维码 / 拉起支付页面
   - 设置回调地址：https://your-backend.com/webhook/wechat
   ↓
5. 用户扫码支付 1000 CNY（微信收款到项目方账户）✅
   ↓
6. 微信支付回调后台：
   POST /webhook/wechat
   {
       "order_id": "ORDER_20251213_001",
       "amount": 1000,
       "status": "success",
       "signature": "xxx"  // 验证回调真实性
   }
   ↓
7. 后台验证回调签名 ✅ → 更新订单状态：已支付
   ↓
8. 后台调用合约（运营方私钥签名）：
   NodeManager.grantNodeFromFiat(
       user: 0xabc...,
       nodeType: BIG,
       shares: 1,
       orderId: "ORDER_20251213_001"
   )
   ↓
9. 合约执行：
   - 验证 msg.sender == operator（只有运营方可调用）
   - 验证订单号未被使用（防止双花）：!usedOrderIds[orderId]
   - ⭐ 标记订单已使用：usedOrderIds[orderId] = true
   - ⭐ 只记录节点份数：userNodes[0xabc].bigNodeShares += 1
   - 记录法币购买历史（审计用）
   - 触发事件：NodeGrantedFromFiat(user, BIG, 1, 1000 CNY, orderId)
   ↓
10. 合约交易成功 ✅
   ↓
11. 后台更新订单状态：已完成 + 记录交易哈希
   ↓
12. 前端显示：购买成功！大节点 +1

---

关键点：
  ✅ 法币收入在链外（项目方银行账户）
  ✅ 合约只记录节点份数，不涉及 EPH 转账
  ✅ 国库（Treasury）不会因为法币购买而增加 EPH
  
建议：
  ⭐ 项目方定期用法币收入购买 EPH，手动充值到 Treasury
  ⭐ 增强透明度，让国库资金持续增长
```

---

### 8.2 用户资金流转（整体流程）⭐ 原有内容

```
EPH 生态入口（外部依赖）：
┌────────────────────────────────────┐
│  Pancake v3: EPH-USDT 池            │
├────────────────────────────────────┤
│  用户用 USDT 买 EPH                 │
│  项目方手动管理流动性               │
│  PriceOracle 读取价格（只读）       │
└────────────────────────────────────┘

↓ 用户持有 EPH

用户注册流程：
1. 用户调用 AccountManager.register(referrer)
   → AccountManager 调用 UserWalletFactory.createWallet(user)
   → 为用户创建独立 UserWallet（EIP1167）

用户购买节点：
1. 用户 EOA 钱包授权 EPH 给 NodeManager
2. 用户调用 NodeManager.buyNode(BIG, 2)  // 购买 2 份大节点
   → NodeManager 从 EOA 扣 2000 EPH
   → 2000 EPH 打到 Treasury（国库）
   → 记录：user.bigNodeShares = 2

用户下单流程：
1. 用户 EOA 钱包授权 EPH 给 UserWallet
2. 用户调用 BondCore.createBond(packageId, 300U, useInternal=false)
   → BondCore 调用 UserWallet.deductForBond(300U, false)
   → UserWallet 查询 PriceOracle.getEPHPriceUSDT() = 0.1 USDT/EPH
   → 计算需要 EPH = 300U / 0.1 = 3000 EPH
   → UserWallet 从 EOA 扣 3000 EPH
   → 90% (2700 EPH) 留 UserWallet，10% (300 EPH) 打国库
   → BondCore 记录订单

LCV 交易（触发节点税收）：
1. 用户在 Pancake v2 买入 1000 LCV
   → LCVToken 扣 3% 买税 = 30 LCV
   → 30 LCV 转给 NodeManager
   → NodeManager.distributeRewards(15 LCV 大节点, 15 LCV 小节点)
   → 按权重分配，累积到 pendingRewards

节点奖励提取：
1. 用户调用 NodeManager.claimRewards()
   → NodeManager 查询 pendingRewards
   → 转 LCV 到用户 UserWallet
   → UserWallet.receiveReward(LCV, amount, currentPrice)  // 标记 DAPP 来源

用户复投流程：
1. 用户调用 BondCore.reinvest(bondId, useInternal=true)
   → BondCore 调用 UserWallet.deductForBond(50U, true)
   → 扣除 UserWallet 的 **内部利息/收益 U 余额**（纯记账）
   → BondCore 触发 RewardDistributor.distributeRewards(user, 50U * 50%)

动态奖励发放：
1. 第二天 0 点后首次交互
   → RewardDistributor.buyLCV(dailyRewardPoolU)
   → InteractionContract 用 EPH 买 LCV
2. 分配奖励：
   for (user in rewardRecipients) {
       wallet = AccountManager.getWallet(user);
       price = PriceOracle.getLCVPriceUSDT();  // 通过 EPH 价格计算
       UserWallet(wallet).receiveReward(LCV, reward, price);  // 标记 DAPP 来源
   }

用户提现本金/利息：
1. 用户调用 BondCore.claimPrincipal(bondId)
   → BondCore 计算可提现额度
   → InteractionContract.transferEPH(userWallet, amount)
   → EPH 打到 UserWallet（标记为"其他来源"）
2. 用户调用 UserWallet.withdraw(EPH, amount)
   → 转到用户 EOA 钱包

用户卖 LCV（触发盈利税）：
1. 用户调用 UserWallet.withdraw(LCV, 100)
   → UserWallet.calculateProfitTax(100) → 25 LCV（盈利税）
   → 75 LCV 转到用户 EOA
   → 25 LCV 转到 InteractionContract
2. 用户在 Pancake v2 卖出 75 LCV
   → LCVToken.transfer(user, pair, 75)
   → 触发卖税 3%（节点 3% → NodeManager）
```

---

## 九、核心参数配置表 ✅ 全部确认

### ✅ 已确认配置（所有关键参数）

#### 网络 & 环境
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 网络 | BSC 测试网 | 先测试，后上主网 |
| 时区 | UTC | 爆破池 14:00/18:00 使用 UTC |
| RPC | https://data-seed-prebsc-1-s1.binance.org:8545/ | BSC 测试网 |

#### EPH-USDT 池
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 管理方式 | 用户自己充值 | 项目方不管理，合约只读价格 |
| 初始价格建议 | 1 EPH = 0.1 USDT | 仅供参考，由市场决定 |
| 池子类型 | Pancake v3 | 外部依赖，干净的池子 |

#### InteractionContract 资金池
| 参数 | 确认值 | 说明 |
|------|--------|------|
| EPH 初始充值 | 2500 万 EPH | 用于债券本金/利息、买LCV、控价 |
| LCV 预存池 | 100 万 LCV | 部署时自动分配（从总量中） |
| 国库分成比例 | 10% | 用户入金的 10% 打国库 |
| 控价阈值 | 5% | 可管理员动态调整（1%-20%） |

#### NodeManager 配置
| 参数 | 确认值 | 说明 |
|------|--------|------|
| **大节点** | | |
| - 价格 | 1000 EPH/份 | 链上购买使用 EPH |
| - 供应量 | 1000 份 | 可售完后管理员增加 |
| - 权重 | 10 | 税收分配权重 |
| **小节点** | | |
| - 价格 | 100 EPH/份 | 链上购买使用 EPH |
| - 供应量 | 10000 份 | 可售完后管理员增加 |
| - 权重 | 1 | 税收分配权重 |
| **收益方式** | 自动到账 | 打到 UserWallet，用户体验好 |

#### UserWallet 配置
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 升级方案 | UUPS Proxy | 可升级，保留后续优化能力 |
| 授权管理 | 动态 | 管理员可添加/移除授权合约 |
| 部署成本 | ~80k gas/用户 | 比纯 EIP1167 稍贵，但可升级 |

#### 奖励计算方案
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 小区业绩计算 | 离线 + Merkle Proof | 链上验证，链下计算 |
| 触发机制 | 用户触发 + Bot 兜底 | 触发者得 0.5% 奖池奖励 |

#### 法币购买节点 ⭐ 简化方案
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 实现方式 | 前端告诉合约购买数量 | 不实现法币支付集成 |
| 合约函数 | `grantNodeFromFiat(user, type, shares, orderId)` | 运营方调用 |
| 支付流程 | 链外处理 | 项目方自行处理法币收款 |

#### 权限管理
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 运营方权限 | Gnosis Safe 多签 | 强烈推荐，防止单点风险 |
| 国库地址 | Gnosis Safe 多签 | 强烈推荐 |
| 管理员地址 | Gnosis Safe 多签 | 强烈推荐 |

#### 历史数据导入 ⭐
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 历史账号数量 | 建议先测试 100 个 | 测试网验证流程 |
| 历史节点数量 | 建议先测试 50 个 | 测试网验证流程 |
| 导入方案 | 分批导入 | 每批 50-100 个，避免 gas 过高 |
| 主网策略 | 根据实际数据量调整 | 可能需要多次交易 |

#### 账号管理
| 参数 | 确认值 | 说明 |
|------|--------|------|
| 账号修改 | 迁移节点到新账号 | 包括节点份数、UserWallet 所有权 |
| 推荐关系 | 同时迁移 | 保持推荐树完整性 |

#### 其他配置
| 参数 | 确认值 | 说明 |
|------|--------|------|
| TWAP 价格 | 暂不使用 | MVP 用 spot price，后续升级 |
| 审计计划 | 主网前必须 | 预算 1-3 万 USDT |
| Bot 部署 | 需要准备 | 简单 VPS 即可（$5/月） |

---
### 🔴 P0 - 必须确认（7个，影响核心开发）

---

## 十、开发准备就绪检查清单 ✅

### ✅ 所有关键决策已确认

- [x] 网络环境：BSC 测试网
- [x] 时区设置：UTC
- [x] EPH-USDT 池：外部管理，合约只读
- [x] InteractionContract：2500 万 EPH 初始充值
- [x] 节点配置：价格、供应量、权重全部确定
- [x] UserWallet：UUPS Proxy + 动态授权
- [x] 小区业绩：离线计算 + Merkle Proof
- [x] 法币购买：简化方案，前端告知
- [x] 权限管理：多签名（Gnosis Safe）
- [x] 控价阈值：可调整（默认 5%）
- [x] 账号迁移：包含节点迁移

### 📋 完整合约列表（15个）

#### 基础层（5个）
1. ✅ `EPHToken.sol` - EPH 代币（10亿供应）
2. ✅ `LCVToken.sol` - LCV 代币（2100万供应，含税收逻辑）
3. ✅ `Treasury.sol` - 国库（多签）
4. ✅ `PriceOracle.sol` - 价格预言机（读取 v2/v3 价格）
5. ✅ `AccessControl.sol` - 权限管理

#### UserWallet 层（2个）
6. ✅ `UserWalletFactory.sol` - 钱包工厂（UUPS Proxy）
7. ✅ `UserWallet.sol` - 用户钱包（资金隔离、盈利税计算）

#### Account 层（2个）
8. ✅ `AccountManager.sol` - 账号管理（注册、推荐、迁移）
9. ✅ `NodeManager.sol` - 节点管理（购买、份数、税收分配）

#### Bond 层（3个）
10. ✅ `BondCore.sol` - 债券核心（下单、复投、限制）
11. ✅ `BondPackages.sol` - 套餐管理（10/30/60天，利率增长）
12. ✅ `BondRelease.sol` - 释放管理（本金/利息多阶段计算）

#### Reward 层（7个）
13. ✅ `RewardDistributor.sol` - 奖励分发器（总协调）
14. ✅ `NodeReward.sol` - 节点奖励（8%）
15. ✅ `ReferralReward.sol` - 推荐奖励（15%，直推5%+间推10%）
16. ✅ `PerformanceReward.sol` - 业绩奖励（50%，Merkle Proof）
17. ✅ `LPReward.sol` - LP奖励（15%）
18. ✅ `DynamicTax.sol` - 动态税（7%，项目方地址）
19. ✅ `BombPool.sol` - 爆破池（5%，用户触发，UTC时区）

#### Interaction 层（2个）
20. ✅ `InteractionContract.sol` - 全局资金池（控价机制）
21. ✅ `LiquidityManager.sol` - 流动性管理（应急撤LP）

**总计：21个核心合约**

---
   - 用于：债券本金/利息释放、每日购买 LCV、控价机制
   - 建议：2000 万~3000 万 EPH（根据预期首月债券规模）
   - 计算依据：
     ```
     假设首月目标：1000 个用户，平均 500U/人 = 50 万 U
     需要 EPH（假设 1 EPH = 0.1 USDT）：50 万 U / 0.1 = 500 万 EPH
     安全系数 4-6 倍：2000 万 ~ 3000 万 EPH
     ```

#### NodeManager 配置
2. **节点 EPH 价格**（链上购买使用）：
   - 大节点多少 EPH/份？（建议：1000 EPH）
   - 小节点多少 EPH/份？（建议：100 EPH）

3. **节点供应量**：
   - 大节点最多卖多少份？（建议：1000 份，可售完后增加）
   - 小节点最多卖多少份？（建议：10000 份）

4. **节点权重**：
   - 大节点 1 份 = 多少权重？（建议：10）
   - 小节点 1 份 = 多少权重？（建议：1）
   - 或者：权重一样（都是 1），只是价格不同？

5. **节点收益提取**：
   - 方案 A：自动到账（打到 UserWallet）⭐ 推荐，用户体验好
   - 方案 B：手动 claim（节省 gas，但用户需要主动领取）

#### 历史数据迁移
6. **中心化账号同步**：
   - 历史账号数据有多少？（例如：1000 个？10000 个？）
   - 是否需要批量导入？（如果超过 500 个，建议分批）

7. **历史节点数据**：
   - 中心化系统里有多少历史节点数据？
   - 是否需要批量导入（可能很贵 gas）？
   - 建议：如果超过 100 个地址，分批导入（每次 50-100 个）

---

### 🟡 P1 - 建议确认（6个，影响功能完整性）

### 🟡 P1 - 建议确认（6个，影响功能完整性）

#### UserWallet 设计
8. **UserWallet 升级方案**：
   - 方案 A：**纯 EIP1167**（不可升级，Gas 最便宜，~50k gas）⭐ 推荐 MVP
   - 方案 B：**UUPS Proxy**（可升级，Gas 稍贵，~80k gas）⭐ 推荐正式版
   - 建议：测试网先用 EIP1167，主网用 UUPS（保留升级能力）

9. **UserWallet 授权合约**：
   - 方案 A：部署时固定（BondCore、LCVToken 等）⭐ 推荐，更安全
   - 方案 B：管理员可动态添加/移除 ⚠️ 灵活但风险高

#### 奖励计算
10. **小区业绩计算**：
    - 方案：**离线计算 + Merkle Proof** ⭐ 推荐
    - 你是否接受这个方案？
    - 需要配套的后台服务计算业绩并生成 Merkle Tree

#### 法币购买节点
11. **法币支付方式**：
    - 支持哪些支付方式？（微信支付、支付宝、银行卡？）
    - 使用哪个第三方支付服务商？（例如：ping++、paypal、stripe？）

12. **节点法币定价**：
    - 大节点多少 CNY？（例如：1000 CNY）
    - 小节点多少 CNY？（例如：100 CNY）
    - 价格是否固定？还是随 EPH 价格浮动？

#### 运营权限
13. **运营方权限**：
    - 运营方地址是？（用于调用 grantNodeFromFiat）
    - 是否需要多签？（Gnosis Safe，强烈推荐）⭐

---

### 🟢 P2 - 可后续调整（6个，不影响核心开发）

14. **TWAP 价格**：
    - 是否使用 TWAP 代替 spot price？
    - 建议：MVP 用 spot，正式版升级到 TWAP（更安全）

15. **升级方案**：
    - 关键合约是否需要可升级？
    - 建议：InteractionContract、BondCore、RewardDistributor 用 UUPS Proxy

16. **多签地址**：
    - 国库、管理员是否用多签（Gnosis Safe）？
    - 建议：主网强制使用多签 ⭐

17. **Bot 部署**：
    - 项目方是否有服务器部署 Node.js Bot（兜底触发）？
    - 建议：准备一个简单的 VPS（$5/月）

18. **审计预算**：
    - 是否准备了审计预算（1~3 万 USDT）？
    - 建议：主网上线前必须审计 ⭐

19. **触发奖励比例**：
    - 爆破池触发奖励默认 0.5%，是否需要调整？
    - 可以后续通过管理员函数动态调整

---

### 📋 待确认问题总结

| 优先级 | 数量 | 影响 | 建议时间 |
|--------|------|------|---------|
| 🔴 P0 | 7个 | 必须确认，影响核心开发 | 开发前确认 |
| 🟡 P1 | 6个 | 建议确认，影响功能完整性 | 开发初期确认 |
| 🟢 P2 | 6个 | 可后续调整，不阻塞开发 | 开发中/上线前确认 |
| **总计** | **19个** | **已确认 5 个，待确认 14 个** | |

---

---

## 十、总结：UserWallet + NodeManager 方案的优势 ⭐ 新增

### 与原方案对比

| 维度 | 原方案（InteractionContract 统一管理） | UserWallet + NodeManager 方案 |
|------|--------------------------------------|------------------------------|
| **资金隔离** | 所有用户余额混在一起 | 每个用户独立钱包 ✅ |
| **DAPP 来源识别** | LCVToken 复杂记账 | UserWallet 天然隔离 ✅ |
| **节点管理** | AccountManager 混合管理 | NodeManager 独立管理 ✅ |
| **税收分配** | 需手动转账 | NodeManager 自动加权分配 ✅ |
| **权限控制** | 依赖 msg.sender 检查 | owner + 授权合约 ✅ |
| **可审计性** | 复杂的 mapping 嵌套 | 清晰的合约边界 ✅ |
| **部署成本** | 无额外成本 | ~50k gas/用户（极低）✅ |
| **升级灵活性** | 牵一发动全身 | UserWallet/NodeManager 可独立升级 ✅ |
| **盈利税计算** | LCVToken 内复杂逻辑 | 委托给 UserWallet ✅ |
| **资金守恒验证** | 需遍历所有 mapping | 直接查询 UserWallet 余额 ✅ |

### 核心优势总结

✅ **模块化**：9 大合约层（新增 UserWallet + NodeManager），职责清晰，便于测试  
✅ **可扩展**：预留升级接口，支持参数调整  
✅ **安全优先**：多重权限控制、资金池隔离、控价机制、UserWallet 权限管理、NodeManager 防作弊  
✅ **Gas 优化**：EIP1167 极低成本、离线计算 + 链上验证、事件替代存储、NodeManager 延迟发放  
✅ **可审计**：清晰的依赖关系、完整的测试覆盖、资金流转透明  
✅ **完美契合需求**：天然实现"DAPP 来源识别"与"盈利税计算"、节点加权分配  

### NodeManager 方案亮点 ⭐

✅ **独立管理**：节点购买、份数记录、税收分配、奖励提取，职责清晰  
✅ **加权分配**：自动按权重分配税收，无需手动计算  
✅ **防作弊**：禁止凭空创建节点，历史数据同步有时间锁  
✅ **延迟发放**：税收先累积，用户主动 claim，节省 gas  
✅ **灵活配置**：价格、权重、供应量都可以管理员调整  

---

**制定日期**：2025-12-13  
**版本**：v2.4（法币购买节点方案简化：合约只记录份数，不涉及 EPH 转账）  
**下一步**：确认 22 个关键问题后进入代码实现阶段

---

## 附录：EPH-USDT Pancake v3 池创建指南 ⭐ 新增

### A.1 创建方式（两种选择）

#### **方式 1：通过 Pancake 前端（推荐，简单）**
1. 访问 Pancake v3 官网：https://pancake.finance/liquidity
2. 连接钱包（确保有 EPH 和 USDT）
3. 点击"Add Liquidity" → 选择"v3"
4. 选择代币对：EPH / USDT
5. 设置费率档：0.25%（中等流动性）或 0.05%（高流动性）
6. 设置价格区间：
   - 最小价格：例如 0.05 USDT/EPH
   - 最大价格：例如 0.2 USDT/EPH
   - 当前价格：例如 0.1 USDT/EPH（初始价格）
7. 输入数量：例如 100 万 EPH + 10 万 USDT
8. 确认交易，获得 NFT 头寸

#### **方式 2：通过合约调用（适合脚本化部署）**
使用 Foundry 脚本调用 Pancake v3 NonfungiblePositionManager：

```solidity
// script/CreateEPHUSDTPool.s.sol
contract CreateEPHUSDTPoolScript is Script {
    function run() external {
        uint256 pk = vm.envUint("PRIVATE_KEY");
        address npm = vm.envAddress("PANCAKE_V3_NPM");
        address eph = vm.envAddress("EPH");
        address usdt = vm.envAddress("USDT");
        uint24 fee = 2500;  // 0.25%
        
        // 计算 sqrtPriceX96（初始价格 1 EPH = 0.1 USDT）
        uint160 sqrtPriceX96 = 25054144837504793118641380156; // 对应 0.1 USDT/EPH
        
        vm.startBroadcast(pk);
        
        // 1. 创建并初始化池（如果不存在）
        INonfungiblePositionManager(npm).createAndInitializePoolIfNecessary(
            eph,
            usdt,
            fee,
            sqrtPriceX96
        );
        
        // 2. 添加流动性（铸造 NFT 头寸）
        INonfungiblePositionManager.MintParams memory params = INonfungiblePositionManager.MintParams({
            token0: eph < usdt ? eph : usdt,
            token1: eph < usdt ? usdt : eph,
            fee: fee,
            tickLower: -887220,  // 全范围流动性
            tickUpper: 887220,
            amount0Desired: 1_000_000 ether,  // 100 万 EPH
            amount1Desired: 100_000 * 1e6,    // 10 万 USDT（6 位小数）
            amount0Min: 0,
            amount1Min: 0,
            recipient: msg.sender,
            deadline: block.timestamp + 1 hours
        });
        
        (uint256 tokenId, , , ) = INonfungiblePositionManager(npm).mint(params);
        
        console.log("EPH-USDT Pool created, NFT tokenId:", tokenId);
        
        vm.stopBroadcast();
    }
}
```

### A.2 管理 NFT 头寸

创建后，你会获得一个 NFT（ERC721），代表你在池子里的流动性头寸。

#### **查看头寸信息**
```solidity
INonfungiblePositionManager(npm).positions(tokenId);
// 返回：流动性、代币数量、手续费等
```

#### **收取手续费**
```solidity
INonfungiblePositionManager(npm).collect(
    INonfungiblePositionManager.CollectParams({
        tokenId: tokenId,
        recipient: treasury,  // 打到国库
        amount0Max: type(uint128).max,
        amount1Max: type(uint128).max
    })
);
```

#### **调整价格区间**（如果需要）
```solidity
// 1. 移除旧流动性
npm.decreaseLiquidity(...);
npm.collect(...);

// 2. 铸造新头寸（新的价格区间）
npm.mint(...);
```

### A.3 推荐配置（参考）

| 参数 | 建议值 | 说明 |
|------|-------|------|
| **初始价格** | 1 EPH = 0.1 USDT | 根据你的经济模型调整 |
| **初始流动性** | 100 万 EPH + 10 万 USDT | 确保足够深度 |
| **费率档** | 0.25%（2500）| 中等流动性，适合大多数代币 |
| **价格区间** | 0.05~0.2 USDT/EPH | 覆盖初始价格上下 2 倍 |

### A.4 注意事项

⚠️ **NFT 头寸妥善保管**：丢失 NFT 就无法管理流动性  
⚠️ **定期收取手续费**：累积的手续费不会自动复投  
⚠️ **监控价格区间**：如果价格超出区间，流动性会变成单一代币  
⚠️ **无常损失**：v3 的无常损失比 v2 更大（因为流动性集中）  

---

