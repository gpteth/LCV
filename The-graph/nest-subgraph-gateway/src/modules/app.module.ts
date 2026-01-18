import { Module } from "@nestjs/common";
import { SubgraphModule } from "./subgraph/subgraph.module";

@Module({
  imports: [SubgraphModule],
})
export class AppModule {}


