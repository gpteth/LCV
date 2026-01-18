# Keeper（独立工程）

这个目录是 **独立的 keeper 工程**：只负责“每日结算 + 自动发放”，避免与主合约/前端工程混在一起。

## 依赖

- Foundry `cast` / `forge`（本地运行脚本）
- 一个 `deployments.json`（只要包含所需合约地址即可）

> 不依赖前端目录结构；不强制使用主工程的 `lcv-vue-frontend/public/deployments.json`。

## 目录结构

- `keeper/auto_release_day.sh`：每日一键脚本（T+1兑付→finalize→compute→release）
- `keeper/deploy_node_reward.sh`：部署 NodeManager/NodeReward 并接入现有系统（可选）
- `keeper/demo_generate_rewards.sh`：Anvil 演示脚本（生成非 0 数据，便于前端验收）
- `keeper/env.example`：环境变量示例

## 快速开始（Anvil 示例）

### ✅ 一键在 8558 / 8559 上生成可验收的“动态收益”

这个命令会自动识别链 ID（8558=31337，8559=31338），选择对应的前端 deployments 文件，并完成：
下单/复投造数据 → 推进到 T+1 → 跑 keeper（兑付→finalize→compute→release）。

```bash
# 31337 / 8558
RPC_URL="http://127.0.0.1:8558" ./keeper/run_demo_on_rpc.sh

# 31338 / 8559
RPC_URL="http://127.0.0.1:8559" ./keeper/run_demo_on_rpc.sh
```

1) 准备 deployments 文件（建议复制一份，避免改动主工程）

```bash
cp ../lcv-vue-frontend/public/deployments.json ./deployments.local.json
```

2) 设置环境变量并运行

```bash
export RPC_URL="http://127.0.0.1:8558"
export PRIVATE_KEY="0x..."
export DEPLOYMENTS_JSON="$PWD/deployments.local.json"

./keeper/auto_release_day.sh
```

## 常用参数

- `DAY`：要处理的 activity day（默认：链上 dayNow-1）
- `RELEASE_BACK_DAYS`：对最近多少天执行 RR/PR 的线性释放（默认 7）
- `RR_BATCH/PR_BATCH/NR_BATCH`：compute 分批大小
- `RELEASE_PAGE`：releaseDay 分页大小

## 说明：与主工程的关系

主工程中的 `script/keeper/*` 目前会作为 **兼容入口** 保留（wrapper），内部调用本目录脚本。
后续你可以只使用 `keeper/` 目录进行运维与部署。


