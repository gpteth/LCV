# LCV Vue Frontend (独立版)

这是一个**独立**的 Vue3 前端工程，用于在本地/局域网环境下与 LCV 合约（Anvil）进行交互测试。

## 1) 环境要求
- Node.js >= 18
- MetaMask（或任意 EIP-1193 钱包）

## 2) 配置
复制环境变量文件：

```bash
cp env.example .env.local
```

关键配置说明：
- `VITE_RPC_URL`: 例如 `http://192.168.110.83:8558`
- `VITE_CHAIN_ID`: 例如 `31337`
- `VITE_DEPLOYMENTS_URL`: 部署地址 JSON 的 URL（默认读取本工程 `public/deployments.json`）

你可以把合约工程里的 `testdata/deploy_full_bond_b2.json` 复制成：
`lcv-vue-frontend/public/deployments.json`

## 3) 安装/启动

```bash
npm install
npm run dev -- --host 0.0.0.0 --port 5174 --strictPort
```

## 4) 页面
- **债券社区**：等级 / 个人业绩 / 小区业绩 / 小区加成业绩 / 全网小区加成业绩
- **债券下单**：10/30/60天套餐 + 下单 + 复投 + 投资列表 + 领取
- **动态收益**：节点收益/爆破池/推广/小区（按合约实际可领）
- **爆破池**：14:00奖池 / 18:00奖池 / 下单奖池（今日/昨日记录 + owner 结算按钮）


