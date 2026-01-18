# NestJS 子图网关（Java 只传 ID 即可）

目标：让 Java/其它后端只调用一个 REST：

- `GET /subgraph/account/:eoa`

由本服务内部去调用 The Graph 子图（GraphQL），实现：
- 输入 EOA → 判断是否注册
- 若注册 → 返回本人 EOA + 上级 referrer + wallet

---

## 1) 启动前置

- 你本机 graph-node + 子图已启动
- 子图 endpoint（默认）：
  - `http://192.168.110.223:8000/subgraphs/name/lcv/bondcore`

---

## 2) 安装依赖

```bash
cd "The-graph/nest-subgraph-gateway"
npm install
```

---

## 3) 启动服务

默认监听 `0.0.0.0:3000`（局域网可访问）：

```bash
npm run start
```

可通过环境变量覆盖：

```bash
HOST=0.0.0.0 PORT=3000 \
SUBGRAPH_URL="http://192.168.110.223:8000/subgraphs/name/lcv/bondcore" \
npm run start
```

---

## 4) 调用（给 Java/后端）

示例：

- `GET http://192.168.110.223:3000/subgraph/account/0xa0Ee7A142d267C1f36714E4a8F75612F20a79720`

返回：

- 未注册：`{ "registered": false }`
- 已注册：`{ "registered": true, "selfEOA": "...", "referrerEOA": "...", "wallet": "...", "indexedAt": 123 }`


