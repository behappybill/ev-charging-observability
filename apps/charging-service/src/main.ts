import 'reflect-metadata';
import { Module } from '@nestjs/common';
import { NestFactory } from '@nestjs/core';
import { HealthController, SessionsController } from './sessions.controller';
import { SessionsService } from './sessions.service';
import { logger } from './logger';

@Module({ controllers: [SessionsController, HealthController], providers: [SessionsService] })
class AppModule {}

async function bootstrap() {
  const app = await NestFactory.create(AppModule, { logger: ['error', 'warn'] });
  app.enableShutdownHooks();
  const port = Number(process.env.PORT ?? 3000);
  await app.listen(port);
  logger.info({ port }, 'charging-service listening');
}
bootstrap();
