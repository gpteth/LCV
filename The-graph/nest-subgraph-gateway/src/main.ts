import "reflect-metadata";

import { NestFactory } from "@nestjs/core";
import { AppModule } from "./modules/app.module";

async function bootstrap() {
  const app = await NestFactory.create(AppModule, { cors: true });

  // 对外监听：局域网可访问
  const host = process.env.HOST ?? "0.0.0.0";
  const port = Number(process.env.PORT ?? "3000");

  await app.listen(port, host);
  // eslint-disable-next-line no-console
  console.log(`[nest-subgraph-gateway] listening on http://${host}:${port}`);
}

bootstrap().catch((e) => {
  // eslint-disable-next-line no-console
  console.error(e);
  process.exit(1);
});


