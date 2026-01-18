# The Graph 新手教程（Anvil｜监听 BondCreated｜给后端拉取）

> 适用对象：完全新手 / 第一次用 The Graph  
> 目标：在本地 Anvil 上监听：
> - `BondCore.BondCreated(...)`（下单数据）
> - `AccountManager.Registered(...)`（注册关系：userEOA/referrer/wallet）
>
> 把它们索引成 GraphQL，让后端可以实时（轮询）拉取。

---

## 0. 你要先理解的 3 个概念（很重要）

### 0.1 合约不能主动推给后端
EVM 合约**不能发 HTTP 请求**，所以它没法“主动推送给后端”。

正确做法是：
- 合约 `emit Event`
- 索引器/后端去“监听/索引”事件

### 0.2 The Graph 的角色
The Graph = **索引器**：
- 它从链上读区块/日志
- 把事件整理成数据库表（Entity）
- 对外提供 GraphQL 查询接口（你来查它）

### 0.3 “实时”的意思
The Graph 通常是“秒级到几十秒级”的近实时索引。后端想实时拿增量，通常用：
- **轮询 GraphQL**（每 1~2 秒）
- 用 `blockNumber` / `timestamp` 做游标（只拉新增）

---

## 1. 本仓库已经帮你准备好了什么？

在仓库根目录下有一个独立目录：

- `The-graph/graph-node/`：Graph Node + Postgres + IPFS（docker-compose）
- `The-graph/subgraph-bondcore/`：子图工程（索引 `BondCreated` → `BondOrder`，索引 `Registered` → `Account`）
- `The-graph/scripts/sync-bondcore-from-deployments.sh`：从 deployments 同步 `BondCore / AccountManager` 地址到 `subgraph.yaml`

子图最终会生成一个查询接口（同网段可访问）：

- `http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`

> 注意：**真正的 GraphQL 查询 endpoint 是上面这个**（不带 `/graphql`）。  
> `.../graphql` 更多是给浏览器里的 GraphiQL UI 用的入口。
>
> 说明：把 `192.168.1.100` 换成你运行 graph-node 那台机器的局域网 IP；  
> 如果你就在同一台机器本地访问，也可以用 `127.0.0.1`。

---

## 2. 前置条件（你要先具备什么）

### 2.1 你需要启动 Anvil + 部署合约
确保你的 Anvil 节点在跑（例如 8558 / 8559），并且合约已经部署完成、前端 deployments 已同步。

例如（仓库已有一键脚本）：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash script/dev/up-anvil-dual.sh
```

### 2.2 你需要 Docker Desktop 正常运行
在 Mac 上先打开 Docker Desktop，然后终端验证：

```bash
docker info
```

能输出 Server 信息就表示 Docker daemon OK。

---

## 3. 启动 Graph Node（graph-node + postgres + ipfs）

### 3.1 选择要监听哪个 Anvil
编辑 `The-graph/graph-node/.env`（第一次先拷贝模板）：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
cp -f env.example .env
```

打开 `.env`，你会看到：

- `ANVIL_RPC=http://host.docker.internal:8558`
- `GRAPH_ETHEREUM_NETWORK=anvil`

如果你要监听 8559（31338），把 `ANVIL_RPC` 改成：

- `http://host.docker.internal:8559`

### 3.2 启动容器

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
docker compose up -d
```

### 3.3 判断 graph-node 是否“真正启动完成”
你可以看日志：

```bash
docker logs -n 200 lcv-graph-node
```

当你看到类似这些行，说明 OK：
- `Starting JSON-RPC admin server at: http://localhost:8020`
- `Starting GraphQL HTTP server at: http://localhost:8000`

也可以用 curl 探测：

```bash
curl -I http://192.168.1.100:8000/ | head -n 1
curl -I http://192.168.1.100:8020/ | head -n 1
```

> 8020 返回 405 也没关系，代表服务活着。

---

## 4. 同步合约地址（非常关键）

子图需要知道“要监听哪个合约地址”（至少包含 BondCore + AccountManager）。  
脚本会从前端 deployments 文件读取最新地址并写入子图的 `subgraph.yaml`。
如果地址错了，就算你下单了也索引不到。

本仓库已经提供了同步脚本：从 Vue 前端的 deployments 文件里读 `BondCore` 地址，然后写进 `The-graph/subgraph-bondcore/subgraph.yaml`。

### 4.1 监听 8558（31337）

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash The-graph/scripts/sync-bondcore-from-deployments.sh 8558
```

### 4.2 监听 8559（31338）

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash The-graph/scripts/sync-bondcore-from-deployments.sh 8559
```

---

## 5. 部署子图（subgraph）到本地 graph-node

### 5.1 安装依赖 + 编译

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/subgraph-bondcore"
npm install
npm run codegen
npm run build
```

### 5.2 创建子图 & 部署子图

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/subgraph-bondcore"
npm run create-local
npm run deploy-local
```

成功后你会看到：
- `Deployed to http://192.168.1.100:8000/subgraphs/name/lcv/bondcore/graphql`
- `Queries (HTTP): http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`

---

## 6. 验证：确实能查到 BondCreated（用 curl）

**推荐用 curl 验证**（最稳定，不依赖网页按钮）：

```bash
curl -sS -X POST http://192.168.1.100:8000/subgraphs/name/lcv/bondcore \
  -H 'content-type: application/json' \
  --data '{"query":"{ bondOrders(first: 5, orderBy: timestamp, orderDirection: desc) { id bondId user packageId amountU useInternal txHash blockNumber timestamp } }"}'
```

如果你没有数据：
- 回到前端再下单一次（触发 `BondCreated`）
- 等 2~10 秒
- 再查一次

---

## 7. 后端如何“实时拉取”（Node/NestJS/Express 通用）

### 7.1 GraphQL Endpoint（给后端的地址）
访问地址：
- 同网段访问：`http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`
- 本机访问：`http://127.0.0.1:8000/subgraphs/name/lcv/bondcore`

> 前提：对方能访问你的 8000 端口（防火墙/路由放行）。

### 7.2 增量拉取的核心思路（重要）
后端每隔 1~2 秒执行一次查询：
- 用 `blockNumber_gt: lastBlock`（只拉新增）
- `id`（txHash-logIndex）做去重
- 把 lastBlock 保存下来（生产建议存 DB/Redis）

示例 Query（按 blockNumber 增量）：

```graphql
query($lastBlock: BigInt!) {
  bondOrders(
    first: 100,
    orderBy: blockNumber,
    orderDirection: asc,
    where: { blockNumber_gt: $lastBlock }
  ) {
    id
    bondId
    user
    packageId
    amountU
    useInternal
    txHash
    blockNumber
    timestamp
  }
}
```

---

## 8. 常见报错排查（你这次遇到过的）

### 8.1 `Cannot connect to the Docker daemon ... docker.sock`
原因：Docker Desktop 没启动。  
解决：打开 Docker Desktop，然后 `docker info` 验证。

### 8.2 graph-node 日志：`Database does not use C locale ... must be C`
原因：graph-node 要求 Postgres collation 必须是 `C`。  
解决（会清掉本地索引数据）：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
docker compose down -v
docker compose up -d
```

### 8.3 `graph create/deploy` 报 `ECONNRESET`
原因：多数是 graph-node 还没启动完（8020/8000 尚未 ready）或容器在重启。  
解决：先看 `docker logs lcv-graph-node`，确认它已经打印：
- `Starting JSON-RPC admin server ... :8020`
- `Starting GraphQL HTTP server ... :8000`

### 8.4 GraphiQL 网页按钮没反应
不用纠结网页按钮，直接用 curl POST 查询最稳：  
`POST http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`

---

## 9. 你学会了什么？（复盘）

你现在已经掌握完整链路：
1) 合约 emit `BondCreated`
2) graph-node 读取 Anvil RPC
3) subgraph 把事件写入实体 `BondOrder`
4) 后端通过 GraphQL 增量拉取新订单

下一步如果你要上 BSC 公网：
- graph-node 的 `ANVIL_RPC` 换成 BSC RPC
- `network` 改成对应网络名
- `subgraph.yaml` 的 `address/startBlock` 换成生产合约与部署块高


