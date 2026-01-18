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


