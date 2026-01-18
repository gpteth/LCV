# LCV 项目 - Milestone 1 完成 ✅

## 项目概述

LCV 是一个复杂的 DeFi 项目，包含双代币系统（EPH + LCV）、债券机制、节点奖励和动态收益分配。

本项目是一套运行在 EVM 链上的 LCV 业务合约系统 + 前端交互示例，用于实现“用户注册→债券下单→复投产生可兑付额度→隔日（T+1）触发兑付→奖励拆分计算→用户领取”的完整业务闭环，并在该闭环中引入节点（Node）机制，把交易税/节点税与动态节点奖励结合起来，形成多角色、多模块协作的链上业务流程。

## Milestone 1 状态 ✅

**已完成的合约：**

1. ✅ **EPHToken.sol** - EPH 代币（10亿供应）
2. ✅ **LCVToken.sol** - LCV 代币（2100万供应，带税收机制）
3. ✅ **Treasury.sol** - 国库合约
4. ✅ **PriceOracle.sol** - 价格预言机（读取 Pancake v2/v3 价格）

## 快速开始

### 安装依赖

```bash
# 安装 Foundry（如果还没安装）
curl -L https://foundry.paradigm.xyz | bash
foundryup

# 克隆项目并安装依赖
cd "LCV- project"
forge install
```

### 编译合约

```bash
forge build
```

### 运行测试

```bash
forge test
```

### 部署到 BSC 测试网

```bash
# 设置环境变量
cp .env.example .env
# 编辑 .env 文件，填入你的私钥和配置

# 部署
forge script script/deploy/01_DeployTokens.s.sol:DeployTokens \
    --rpc-url bsc_testnet \
    --broadcast \
    --verify
```

## 📚 项目文档

> **所有文档已整理到 `docs/` 目录，按类别分类**

### 🎯 快速开始
- 📖 **[docs/README.md](./docs/README.md)** - 文档中心（从这里开始！）
- 📋 **[docs/guides/PROJECT_INDEX.md](./docs/guides/PROJECT_INDEX.md)** - 项目导航和索引

### 主要文档分类
- 📅 **[docs/plans/](./docs/plans/)** - 开发计划
  - [DEVELOPMENT_PLAN.md](./docs/plans/DEVELOPMENT_PLAN.md) - 完整开发与测试计划
  - [PLAN_SUMMARY.md](./docs/plans/PLAN_SUMMARY.md) - 开发计划速览
  
- 📊 **[docs/reports/](./docs/reports/)** - 里程碑报告
  - [MILESTONE1_REPORT.md](./docs/reports/MILESTONE1_REPORT.md) - M1 完成报告
  - [MILESTONE2_REPORT.md](./docs/reports/MILESTONE2_REPORT.md) - M2 完成报告
  - [DEPLOYMENT_SUCCESS.md](./docs/reports/DEPLOYMENT_SUCCESS.md) - 部署报告
  
- 📖 **[docs/guides/](./docs/guides/)** - 指南文档
  - [PROJECT_INDEX.md](./docs/guides/PROJECT_INDEX.md) - 项目总览
  - [CONFIG.md](./docs/guides/CONFIG.md) - 配置说明
  
- 📋 **[docs/requirements/](./docs/requirements/)** - 需求文档
  - [lca-requirements.md](./docs/requirements/lca-requirements.md) - 业务需求
  - [LCV-技术开发框架.md](./docs/requirements/LCV-技术开发框架.md) - 技术框架
  
- 🧪 **[docs/tests/](./docs/tests/)** - 测试相关
  - [templates/](./docs/tests/templates/) - 测试模板
  - [reports/](./docs/tests/reports/) - 测试报告
  - [cases/](./docs/tests/cases/) - 测试案例

---

## 项目结构

```
src/
├── tokens/           # 代币合约
│   ├── EPHToken.sol
│   └── LCVToken.sol
├── core/            # 核心合约
│   ├── Treasury.sol
│   └── PriceOracle.sol
├── account/         # 账号管理（Milestone 2）
├── bond/            # 债券系统（Milestone 3）
├── reward/          # 奖励系统（Milestone 4）
└── interaction/     # 交互层（Milestone 5）

test/                # 测试文件
script/              # 部署脚本
```

## 合约说明

### EPHToken.sol
- 总供应：10亿 EPH
- 标准 ERC20
- 无增发/销毁
- 批量转账功能

### LCVToken.sol
- 总供应：2100万 LCV
- 初始分配：2000万到流动性池，100万到交互合约
- 买入税：3%（大节点1.5% + 小节点1.5%）
- 卖出税：23%（大节点1.5% + 小节点1.5% + 销毁20%）
- 交易开关：默认买入禁止，卖出允许
- 白名单：可买入且无税

### Treasury.sol
- 国库合约
- 接收项目收入
- 支持多签（建议使用 Gnosis Safe）
- 可提取 ERC20 和原生代币

### PriceOracle.sol
- 从 Pancake v3 读取 EPH/USDT 价格
- 从 Pancake v2 读取 LCV/EPH 价格
- 计算 LCV/USDT 价格
- 提供价格转换辅助函数

## 配置说明

查看 `CONFIG.md` 了解详细配置参数。

## 开发路线图

- ✅ **Milestone 1（2周）**：基础代币 + 测试 - **已完成并部署到测试网**
  - ✅ EPHToken
  - ✅ LCVToken
  - ✅ Treasury
  - ✅ PriceOracle

- ✅ **Milestone 2（2周）**：UserWallet 层 - **核心合约已完成**
  - ✅ UserWallet (UUPS Proxy)
  - ✅ UserWalletFactory (ERC1967)
  - ⏳ 单元测试
  - ⏳ 部署验证

- ⏳ **Milestone 3（2周）**：账号 & 节点
- ⏳ **Milestone 4（3周）**：债券系统
- ⏳ **Milestone 5（3周）**：奖励系统
- ⏳ **Milestone 6（2周）**：完整集成

## 测试网地址

（部署后更新）

- EPHToken: `<待部署>`
- LCVToken: `<待部署>`
- Treasury: `<待部署>`
- PriceOracle: `<待部署>`

## 安全注意事项

⚠️ **重要提示：**
- 这些合约尚未经过审计
- 仅用于测试网测试
- 主网部署前必须进行专业审计
- 建议使用 Gnosis Safe 多签管理关键权限

## 许可证

MIT
# LCV
