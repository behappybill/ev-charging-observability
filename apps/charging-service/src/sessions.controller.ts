import { Body, Controller, Get, HttpCode, Param, Post } from '@nestjs/common';
import { SessionsService } from './sessions.service';

class StartDto { stationId!: string; connectorId!: number; idTag!: string; meterStartWh!: number; }
class MeterDto { meterWh!: number; }
class StopDto { meterStopWh!: number; }

@Controller('sessions')
export class SessionsController {
  constructor(private readonly sessions: SessionsService) {}

  @Post()
  start(@Body() b: StartDto) {
    return this.sessions.start(b.stationId, b.connectorId ?? 1, b.idTag ?? 'anonymous', b.meterStartWh ?? 0);
  }

  @Post(':id/meter')
  @HttpCode(200)
  meter(@Param('id') id: string, @Body() b: MeterDto) {
    return this.sessions.meter(id, b.meterWh);
  }

  @Post(':id/stop')
  @HttpCode(200)
  stop(@Param('id') id: string, @Body() b: StopDto) {
    return this.sessions.stop(id, b.meterStopWh);
  }

  @Get(':id')
  get(@Param('id') id: string) {
    return this.sessions.get(id);
  }
}

@Controller('healthz')
export class HealthController {
  @Get()
  ok() {
    return { status: 'UP' };
  }
}
