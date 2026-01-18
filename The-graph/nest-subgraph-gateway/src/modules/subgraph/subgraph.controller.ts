import { BadRequestException, Controller, Get, Inject, Param } from "@nestjs/common";
import { SubgraphService } from "./subgraph.service";

function isHexAddressLike(v: string): boolean {
  return /^0x[0-9a-fA-F]{40}$/.test(v);
}

@Controller("subgraph")
export class SubgraphController {
  private readonly subgraph: SubgraphService;

  constructor(@Inject(SubgraphService) subgraph: SubgraphService) {
    // 兼容某些 TS 运行时（如 esbuild/tsx）对 parameter properties 的处理差异
    this.subgraph = subgraph;
  }

  /**
   * Java/任何后端调用方：只传一个 ID（EOA）
   * GET /subgraph/account/:eoa
   */
  @Get("account/:eoa")
  async getAccount(@Param("eoa") eoa: string) {
    if (!isHexAddressLike(eoa)) {
      throw new BadRequestException("Invalid EOA address");
    }
    return await this.subgraph.getAccountByEOA(eoa);
  }
}


