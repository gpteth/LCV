## 回归测试报告（Direction A｜全仓）- 2025-12-17

### 结论

- **全仓 `forge test`：全绿 ✅**
- **通过用例数**：159 / 159（0 failed，0 skipped）

### 本次回归的关键覆盖点（按业务流/模块）

- **债券主链路**：注册→下单→复投→`dailyReinvestU` 记账→T+1 兑付→发奖入 RD
- **T+1 兑付**：too early / no reinvestU / zero price / no liquidity / double redeem 等失败路径
- **RD 拆分**：比例 15/7/8/15/50/5 拆分正确；委托模块（推荐/业绩/炸弹池/节点）机制通过
- **B2 模块**
  - 推荐：compute + claim（直推/间推）
  - 业绩：computeWeights + distributePending + 7天线性释放 claim（24h 解锁第 1/7）
  - 炸弹池：compute + 分段释放 claim
  - 节点动态奖：NodeReward compute + claim（含读取真实 NodeManager 的集成用例）
- **卖出（代理卖）**：`UserWallet.sellLCV` → `InteractionContract.executeSellForWallet`（卖税 3% + 盈利税 25% 拆分）
- **撤LP兜底**：`LiquidityManager.withdrawLCVForRewards`（LCV 不足触发 removeLiquidity，EPH 入国库）
- **账号迁移**：迁移推荐关系 + 节点份额/待领取奖励（不迁移资产/债券/其它奖励状态）
- **90/10 分账口径对齐**：复投口径 `reinvestU=18U`，但 `dailyReinvestU` / 兑付入 RD 按 **90%（16.2U）** 记账

### 本次修复记录（为保证回归全绿）

- 修复了 2 个集成测试断言仍使用旧口径（18U）的问题：
  - `test/bond/BondStep3RewardDistributor.t.sol`
  - `test/bond/BondStep3MerkleClaim.t.sol`
  - 新口径：`dailyReinvestU` / `rd.dayAvailable(day)` 应为 `(reinvestU * 9000) / 10000`（即 16.2U）

### 复现命令

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project" && \
FOUNDRY_DISABLE_NIGHTLY_WARNING=1 forge test
```


