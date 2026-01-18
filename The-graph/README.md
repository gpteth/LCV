# The Graph（本地 Anvil 事件索引｜BondCreated + Account 注册关系）

目标：在本地 Anvil 上监听：
- `BondCore.BondCreated(...)`（下单数据）
- `AccountManager.Registered(...)`（注册关系：userEOA / referrer / userWallet）

并把它们索引成 GraphQL，方便后端实时查询。

新手教程（一步一步，从 0 到 1）：
- `The-graph/TUTORIAL_Anvil_Subgraph_BondCreated.md`

> 说明：The Graph 本身通常是“你来查询它（pull）”，而不是它主动推送（push）。  
> 你后端可以用 **轮询**（例如每 1-2 秒查一次）做到近实时；也可以自己在后端做 WS 监听链上事件（更实时）。

---

## 1) 目录结构

- `The-graph/graph-node/`：Graph Node + Postgres + IPFS（docker-compose）
- `The-graph/subgraph-bondcore/`：子图工程（索引 `BondCreated` + `Registered`）
- `The-graph/scripts/`：辅助脚本（从 deployments 同步 BondCore / AccountManager 地址）

---

## 2) 启动 Graph Node（连接 Anvil）

### 2.1 选择要监听的 Anvil RPC

默认监听 8558（31337）：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
cp -f env.example .env
```

编辑 `.env`：

- `ANVIL_RPC=http://host.docker.internal:8558`
- `GRAPH_ETHEREUM_NETWORK=anvil`

> 如果要监听 8559（31338），把 `ANVIL_RPC` 改成 `http://host.docker.internal:8559` 即可。

### 2.2 启动容器

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
docker compose up -d
```

> 如果你看到 graph-node 日志报错：
> `Database does not use C locale ... collation is en_US.utf8 but must be C`
> 需要清掉 postgres volume 让它重新 init（会删除 graph-node 的本地索引数据）：
>
> ```bash
> cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/graph-node"
> docker compose down -v
> docker compose up -d
> ```

服务端口（默认）：
- GraphQL 查询：`http://192.168.1.100:8000`
- Graph Node 管理：`http://192.168.1.100:8020`
- IPFS：`http://192.168.1.100:5001`

> 说明：把 `192.168.1.100` 换成你运行 graph-node 那台机器的局域网 IP（同网段可访问）。

---

## 3) 同步合约地址（从 deployments.json 自动写入 subgraph.yaml）

> 你重启/重新部署 Anvil 时，合约地址会变化（除非使用持久化 state）。为了避免子图监听错地址，推荐每次部署后执行一次同步。

### 3.1 监听 8558（31337）

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash The-graph/scripts/sync-bondcore-from-deployments.sh 8558
```

### 3.2 监听 8559（31338）

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project"
bash The-graph/scripts/sync-bondcore-from-deployments.sh 8559
```

---

## 4) 部署子图到本地 Graph Node

安装 graph-cli（二选一）：

```bash
npm i -g @graphprotocol/graph-cli
```

或使用 npx：

```bash
npx @graphprotocol/graph-cli --version
```

然后执行：

```bash
cd "/Users/xbl/Desktop/xbl-work/LCV- project/The-graph/subgraph-bondcore"
npm install
npm run codegen
npm run build

# 创建 & 部署到本地 graph-node
npm run create-local
npm run deploy-local
```

---

## 5) 后端怎么“实时获取下单数据”

GraphQL 查询示例（取最近 20 条）：

```graphql
{
  bondOrders(first: 20, orderBy: timestamp, orderDirection: desc) {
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

## 6) ✅ 后端接口：输入 EOA -> 判断是否注册 + 返回上级

约定：
- 子图实体：`Account`
- `Account.id = userEOA（小写 0x...）`（**后端入参必须先 `toLowerCase()`**）
- 若未注册：GraphQL `account(id)` 返回 `null`

GraphQL 查询（后端直接用）：

```graphql
query($id: ID!) {
  account(id: $id) {
    id
    referrer
    wallet
    timestamp
  }
}
```

变量示例：

```json
{ "id": "0xa0ee7a142d267c1f36714e4a8f75612f20a79720" }
```

请求地址（本地默认）：

- `http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`

---

## 7) ✅ 方案 A（推荐）：后端直接查子图 GraphQL（可复制粘贴）

> 一句话：把子图当成“只读数据库”，后端通过 GraphQL 查询拿数据即可。

### 7.1 后端必知：Endpoint + 3 个概念

- **GraphQL Endpoint**：`http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`
- **单条查询**：按主键 `id` 查 1 条（例如 `account(id)`）
- **列表查询**：按条件分页查多条（例如 `accounts(first/skip)`）

> ⚠️ 关键约定：本子图里 `Account.id` 存的是 **小写 EOA**，所以后端入参务必先 `toLowerCase()`。

### 7.2 接口 A1：查“某用户是否注册 + 上级是谁”

**语义**
- 入参：`userEOA`
- 返回：
  - `registered = account != null`
  - 若注册：`selfEOA=account.id`，`referrerEOA=account.referrer`，`userWallet=account.wallet`

**GraphQL**

```graphql
query($id: ID!) {
  account(id: $id) {
    id
    referrer
    wallet
    timestamp
  }
}
```

**变量示例**

```json
{ "id": "0xa0ee7a142d267c1f36714e4a8f75612f20a79720" }
```

**curl 示例（后端同事可直接跑）**

```bash
curl -s -X POST http://192.168.1.100:8000/subgraphs/name/lcv/bondcore \
  -H 'content-type: application/json' \
  --data '{"query":"query($id: ID!){ account(id:$id){ id referrer wallet timestamp } }","variables":{"id":"0xa0ee7a142d267c1f36714e4a8f75612f20a79720"}}'
```

**返回示例（已注册）**

```json
{
  "data": {
    "account": {
      "id": "0xa0ee7a142d267c1f36714e4a8f75612f20a79720",
      "referrer": "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266",
      "wallet": "0x8faeddb4d6a7350d5653cc7a81ec80a5493dcd8c",
      "timestamp": "1782441982"
    }
  }
}
```

**返回示例（未注册）**

```json
{ "data": { "account": null } }
```

### 7.3 接口 A2：分页拉取“所有已注册用户（EOA/referrer/wallet）”

**用途**
- 后端同步数据到自己的 DB
- 批处理团队关系
- 统计/报表

**分页参数**
- `first`：每页条数（建议 100~1000）
- `skip`：跳过条数（`skip = pageIndex * first`，从 0 开始）
- `orderBy / orderDirection`：建议 `timestamp desc`（最新注册在前）

**GraphQL**

```graphql
query($first: Int!, $skip: Int!) {
  accounts(first: $first, skip: $skip, orderBy: timestamp, orderDirection: desc) {
    id
    referrer
    wallet
    timestamp
  }
}
```

**变量示例（第 1 页，每页 100）**

```json
{ "first": 100, "skip": 0 }
```

**curl 示例**

```bash
curl -s -X POST http://192.168.1.100:8000/subgraphs/name/lcv/bondcore \
  -H 'content-type: application/json' \
  --data '{"query":"query($first:Int!,$skip:Int!){ accounts(first:$first,skip:$skip,orderBy:timestamp,orderDirection:desc){ id referrer wallet timestamp } }","variables":{"first":100,"skip":0}}'
```

**如何判断是否还有下一页？**
- 若本页返回条数 `< first`：说明到末尾了
- 否则：`skip += first` 继续拉

### 7.4 （可选）接口 A3：批量查询多个地址（一次查 N 个 EOA）

**用途**
- 后端一次性验证一批用户是否注册
- 把“命中注册的那批”批量返回 referrer/wallet

**GraphQL**

```graphql
query($ids: [ID!]!) {
  accounts(where: { id_in: $ids }) {
    id
    referrer
    wallet
    timestamp
  }
}
```

**变量示例**

```json
{
  "ids": [
    "0xa0ee7a142d267c1f36714e4a8f75612f20a79720",
    "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"
  ]
}
```

---

### 7.5 常见坑（后端最容易踩）

- **EOA 大小写**：必须 `toLowerCase()`，否则 `account(id)` 查不到（返回 null）
- **链/节点不一致**：`chainId=31337` 不代表同一条本地链，必须确保后端访问的就是当前这台机器的 `graph-node`，且 graph-node `.env` 的 `ANVIL_RPC` 指向你实际的 Anvil（8558）

后端“轮询”策略（建议）：
- 每 1-2 秒 query 一次 `bondOrders`，用 `timestamp/blockNumber` 做增量游标（只拉新增）。

---

## 6) 常见问题

### 6.1 为什么我看不到新订单？

排查顺序：
- 确认 graph-node `.env` 的 `ANVIL_RPC` 指向你实际的 Anvil（8558 or 8559）
- 确认 `subgraph.yaml` 的 `source.address` 是当前部署的 `BondCore` 地址（执行一次 sync 脚本）
- 确认链上真的发生了 `BondCreated`（前端下单或用 cast 发送交易）


