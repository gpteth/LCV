import { Inject, Injectable } from "@nestjs/common";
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
  private readonly url: string;
  private readonly http: HttpService;

  constructor(@Inject(HttpService) http: HttpService) {
    // 兼容某些 TS 运行时（如 esbuild/tsx）对 parameter properties 的处理差异
    this.http = http;

    // 默认指向你本机子图（局域网 IP），也可通过环境变量覆盖
    this.url =
      process.env.SUBGRAPH_URL ??
      "http://192.168.110.223:8000/subgraphs/name/lcv/bondcore";
  }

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

  /**
   * 对外只收一个入参：userEOA
   * - 内部自动小写（子图 Account.id 约定）
   */
  async getAccountByEOA(userEOA: string) {
    const id = userEOA.toLowerCase();
    const query =
      "query($id: ID!){ account(id:$id){ id referrer wallet timestamp } }";

    const data = await this.gql<{ account: AccountEntity | null }>(query, { id });

    if (!data.account) return { registered: false };

    return {
      registered: true,
      selfEOA: data.account.id,
      referrerEOA: data.account.referrer,
      wallet: data.account.wallet,
      indexedAt: Number(data.account.timestamp),
    };
  }
}


