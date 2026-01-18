# 后端接口说明（The Graph 子图｜NestJS 可直接用）

> 目标：后端通过 **The Graph 子图**查询“用户是否注册、上级是谁”，并支持**分页**与**批量查询**。  
> 说明：这里的“接口”指后端对 The Graph 发起的 **GraphQL 查询**；你也可以再封装成你自己的 REST API 给前端/其它服务调用。

---

### 1) 基础信息（后端必须知道）

- **子图 GraphQL Endpoint（局域网访问示例）**：`http://192.168.1.100:8000/subgraphs/name/lcv/bondcore`

> 说明：把 `192.168.1.100` 换成你运行 graph-node 那台机器的局域网 IP（同网段可访问）。
- **核心实体（表）**：`Account`
  - **`Account.id`**：用户 **EOA（小写）**
  - **`Account.referrer`**：上级 EOA
  - **`Account.wallet`**：对应的 UserWallet 地址
  - **`Account.timestamp`**：写入子图的区块时间戳（秒）

> ⚠️ 关键约定：子图里 `Account.id` 存的是**小写 EOA**，所以后端入参务必 `toLowerCase()`，否则 `account(id)` 会查不到（返回 `null`）。

---

### 2) GraphQL 接口（后端直接调用）

#### 2.1 接口 A1：传入用户地址 → 判断是否注册 → 返回本人/上级/wallet

**入参**
- `userEOA`（地址字符串，后端需先转小写）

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

**返回口径**
- 未注册：`data.account = null`
- 已注册：`data.account.id/referrer/wallet` 有值

**curl 示例**

```bash
curl -s -X POST http://192.168.1.100:8000/subgraphs/name/lcv/bondcore \
  -H 'content-type: application/json' \
  --data '{"query":"query($id: ID!){ account(id:$id){ id referrer wallet timestamp } }","variables":{"id":"0xa0ee7a142d267c1f36714e4a8f75612f20a79720"}}'
```

---

#### 2.2 接口 A2：分页拉取注册列表（first/skip）

**用途**
- 后端同步注册关系到自己的数据库
- 批处理团队关系/统计

**分页参数**
- `first`：每页条数（建议 100~1000）
- `skip`：跳过条数（`skip = pageIndex * first`，pageIndex 从 0 开始）

**GraphQL**

```graphql
query($first: Int!, $skip: Int!) {
  accounts(
    first: $first
    skip: $skip
    orderBy: timestamp
    orderDirection: desc
  ) {
    id
    referrer
    wallet
    timestamp
  }
}
```

**变量示例**

```json
{ "first": 100, "skip": 0 }
```

**如何判断还有没有下一页？**
- 若本页返回数量 `< first`：说明到末尾了
- 否则：`skip += first` 继续请求

---

#### 2.3（可选）接口 A3：批量查询多个地址（id_in）

**用途**
- 后端一次性验证一批用户是否注册
- 对“已注册用户”批量返回 referrer/wallet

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

**变量示例（注意必须小写）**

```json
{
  "ids": [
    "0xa0ee7a142d267c1f36714e4a8f75612f20a79720",
    "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266"
  ]
}
```

---

### 3) NestJS 封装成你们自己的 REST API（只暴露一个入参：ID）

你现在的诉求是：**后端调用方只需要传入一个 ID（用户地址 EOA）**，其它都在后端写死，不暴露：
- 子图地址 `SUBGRAPH_URL`：后端配置（环境变量或常量）
- GraphQL 查询语句：后端写死
- 任何分页参数：不对外开放（如需同步全量/分页，请做成内部 job）

下面给一个最小可用的 NestJS 例子：  
后端对外只暴露一个 REST 接口：
- `GET /subgraph/account/:eoa`：**只传 1 个参数 eoa** → 返回是否注册 + 上级

> ✅ 这也是你说的“Java 后端不需要写 query/正则，只传入一个 ID 就行”的实现方式：  
> **Java 调 NestJS 的 REST**（只带 ID），**NestJS 内部**再去请求子图（query 写死在 NestJS 里）。

#### ✅ 本仓库已提供“可直接启动”的 NestJS 网关服务（推荐）

我们已经在仓库里内置了一个最小网关服务目录：
- `The-graph/nest-subgraph-gateway/`

它对外只提供一个接口：
- `GET /subgraph/account/:eoa`

默认配置（可按需改环境变量）：
- **监听**：`0.0.0.0:3000`（局域网可访问）
- **子图地址**：`SUBGRAPH_URL=http://192.168.110.223:8000/subgraphs/name/lcv/bondcore`

启动方式：

```bash
cd "The-graph/nest-subgraph-gateway"
npm install
HOST=0.0.0.0 PORT=3000 \
SUBGRAPH_URL="http://192.168.110.223:8000/subgraphs/name/lcv/bondcore" \
npm run start
```

启动后，你的 Java 调用方就可以直接访问：
- `http://192.168.110.223:3000/subgraph/account/{eoa}`

---

#### 3.1 环境变量

在 `.env` 配置：

```bash
SUBGRAPH_URL=http://192.168.1.100:8000/subgraphs/name/lcv/bondcore
```

---

#### 3.2 安装依赖（HttpModule）

> NestJS 常用做法是用 `@nestjs/axios` 的 `HttpService`。

```bash
npm i @nestjs/axios axios
```

---

#### 3.3 `SubgraphModule`

```ts
// subgraph/subgraph.module.ts
import { Module } from "@nestjs/common";
import { HttpModule } from "@nestjs/axios";
import { SubgraphService } from "./subgraph.service";
import { SubgraphController } from "./subgraph.controller";

@Module({
  imports: [HttpModule],
  providers: [SubgraphService],
  controllers: [SubgraphController],
})
export class SubgraphModule {}
```

---

#### 3.4 `SubgraphService`（核心：GraphQL 请求 + 3 个查询）

```ts
// subgraph/subgraph.service.ts
import { Injectable } from "@nestjs/common";
import { HttpService } from "@nestjs/axios";
import { firstValueFrom } from "rxjs";

type AccountEntity = {
  id: string;
  referrer: string;
  wallet: string;
  timestamp: string;
};

@Injectable()
export class SubgraphService {
  private readonly url = process.env.SUBGRAPH_URL!;

  constructor(private readonly http: HttpService) {
    if (!this.url) {
      throw new Error("SUBGRAPH_URL is required");
    }
  }

  // 通用 GraphQL 调用（带超时）
  private async gql<T>(query: string, variables: Record<string, any>) {
    const res = await firstValueFrom(
      this.http.post(
        this.url,
        { query, variables },
        {
          timeout: 5000,
          headers: { "content-type": "application/json" },
        },
      ),
    );

    if (res.data?.errors?.length) {
      throw new Error(`GraphQL errors: ${JSON.stringify(res.data.errors)}`);
    }
    return res.data?.data as T;
  }

  // A1：单地址
  async getAccountByEOA(userEOA: string) {
    // ✅ 对外只收一个入参：userEOA
    // 后端内部规则：
    // - 转小写（子图 Account.id 约定）
    // - 你也可以在这里做更严格的地址校验
    const id = userEOA.toLowerCase(); // ⚠️ 必须小写
    const query = `
      query($id: ID!) {
        account(id: $id) { id referrer wallet timestamp }
      }
    `;
    const data = await this.gql<{ account: AccountEntity | null }>(query, { id });

    if (!data.account) {
      return { registered: false };
    }

    return {
      registered: true,
      selfEOA: data.account.id,
      referrerEOA: data.account.referrer,
      wallet: data.account.wallet,
      indexedAt: Number(data.account.timestamp),
    };
  }

  // A2/A3（分页/批量）如果你们后端需要“同步全量注册关系到数据库”，建议做成内部 job，
  // 不要暴露给外部调用方（避免外部用大分页拖垮 graph-node）。
}
```

---

#### 3.5 `SubgraphController`（对外 REST：只收一个参数 eoa）

```ts
// subgraph/subgraph.controller.ts
import { Controller, Get, Param, Query } from "@nestjs/common";
import { SubgraphService } from "./subgraph.service";

@Controller("subgraph")
export class SubgraphController {
  constructor(private readonly subgraph: SubgraphService) {}

  // GET /subgraph/account/0x....
  @Get("account/:eoa")
  getAccount(@Param("eoa") eoa: string) {
    return this.subgraph.getAccountByEOA(eoa);
  }
}
```

---

### 3.6 ✅ Java 调用方“最简调用”（只传一个 ID，不需要写 query/正则）

假设你的 NestJS 服务部署在（示例）：
- `http://192.168.110.50:3000`

那么 Java 调用方只需要传一个地址参数：

- `GET http://192.168.110.50:3000/subgraph/account/{eoa}`

最小 Java 示例（JDK8+）：

```java
import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.HttpURLConnection;
import java.net.URL;

public class CallNestSubgraph {
  public static void main(String[] args) throws Exception {
    String eoa = "0xa0Ee7A142d267C1f36714E4a8F75612F20a79720"; // 调用方只传这一个参数
    String base = "http://192.168.110.50:3000";            // NestJS 的地址（按你的实际改）

    String api = base + "/subgraph/account/" + eoa;
    HttpURLConnection conn = (HttpURLConnection) new URL(api).openConnection();
    conn.setRequestMethod("GET");
    conn.setConnectTimeout(5000);
    conn.setReadTimeout(5000);

    int code = conn.getResponseCode();
    BufferedReader br = new BufferedReader(new InputStreamReader(
        code >= 200 && code < 300 ? conn.getInputStream() : conn.getErrorStream()
    ));
    StringBuilder sb = new StringBuilder();
    String line;
    while ((line = br.readLine()) != null) sb.append(line);
    br.close();

    System.out.println("HTTP " + code + " => " + sb);
  }
}
```

返回示例：

```json
{ "registered": false }
```

或：

```json
{
  "registered": true,
  "selfEOA": "0xa0ee7a142d267c1f36714e4a8f75612f20a79720",
  "referrerEOA": "0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266",
  "wallet": "0x8faeddb4d6a7350d5653cc7a81ec80a5493dcd8c",
  "indexedAt": 1782441982
}
```

---

### 4) 常见问题（非常重要）

- **为什么后端查不到已注册用户？**
  - 99% 是因为没做 `toLowerCase()`（子图 id 是小写）
- **为什么同样 chainId=31337，但数据不一致？**
  - 因为可能连到了另一条“同 chainId 的本地链”，请确认你的 graph-node `.env` 的 `ANVIL_RPC` 指向正确的 Anvil（8558）


