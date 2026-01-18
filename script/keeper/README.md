# Keeper 自动发放（Option B）—已迁移

> ✅ keeper 工程已独立到项目根目录 `keeper/`。本目录只保留兼容入口（wrapper）。

本目录提供 **“无需用户点击领取”** 的 keeper 脚本：每天（或定时）由管理员/运营账户触发链上结算与自动发放。

## 你将得到什么

- **T+1 兑付 + 拆桶**：`InteractionContract.triggerDailyRedemption(day)` → `RewardDistributor.finalizeDay(day)`
- **推广奖励（7天线性释放）**：`ReferralReward.computeDay(day)` + `ReferralReward.releaseDay(...)`
- **小区业绩（7天线性释放）**：`PerformanceReward.computeWeights(day)` + `PerformanceReward.distributePending(day)` + `PerformanceReward.releaseDay(...)`
- **节点奖励（立即发放）**：`NodeReward.computeDay(day)` + `NodeReward.releaseDay(...)`（若部署且委托启用）
- **炸弹池（按 14/18/24 结算后立即发放）**：`BombPool.settleAt14/18/settleMinute` + `BombPool.releaseDay(...)`

> 注意：脚本需要 **owner 私钥**（因为 `finalizeDay/computeWeights/distributePending/settleAtXX` 是 owner-only）。

## 1) 前置要求

- 已安装 Foundry（`cast` 可用）
- `deployments.json` 里有合约地址（默认使用 `lcv-vue-frontend/public/deployments.json`）
  - 建议包含以下 key：
    - `InteractionContract`
    - `RewardDistributor`
    - `ReferralReward`
    - `PerformanceReward`
    - `BombPool`
    - `NodeReward`（如果启用节点自动发放）

## 2) 一键执行（推荐）

在项目根目录执行（推荐新路径）：

```bash
export RPC_URL="http://127.0.0.1:8558"
export PRIVATE_KEY="0x......"   # owner/keeper
./keeper/auto_release_day.sh
```

## 3) 常用可选参数

- `DEPLOYMENTS_JSON`：指定 deployments 文件路径
- `DAY`：指定 activityDay（UTC day index）。默认：链上当前 day - 1（即“昨天”）
- `RELEASE_BACK_DAYS`：对最近多少天做 RR/PR 释放（默认 7）
- `RR_BATCH/PR_BATCH/NR_BATCH`：compute 分批大小（默认 200）
- `RELEASE_PAGE`：releaseDay 分页大小（默认 200）

示例（指定 deployments & 手动跑某一天）：

```bash
export RPC_URL="http://127.0.0.1:8558"
export PRIVATE_KEY="0x......"
export DEPLOYMENTS_JSON="/abs/path/to/deployments.json"
export DAY=20443
./script/keeper/auto_release_day.sh
```

## 4) 定时任务（crontab 示例）

每天 00:10 跑一次（UTC 对齐建议你自行选择时区）：

```bash
10 0 * * * cd /path/to/LCV-project && RPC_URL="..." PRIVATE_KEY="0x..." ./script/keeper/auto_release_day.sh >> /tmp/lcv-keeper.log 2>&1
```


