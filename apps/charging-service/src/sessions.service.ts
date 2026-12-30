import { Injectable, NotFoundException, ConflictException, BadGatewayException } from '@nestjs/common';
import { randomUUID } from 'node:crypto';
import { logger } from './logger';

export interface ChargingSession {
  id: string;
  stationId: string;
  connectorId: number;
  idTag: string;
  meterStartWh: number;
  meterNowWh: number;
  status: 'Charging' | 'Finished' | 'PaymentFailed';
  startedAt: string;
  stoppedAt?: string;
  paymentId?: string;
}

const PAYMENT_URL = process.env.PAYMENT_URL ?? 'http://localhost:8080';
const WON_PER_KWH = Number(process.env.WON_PER_KWH ?? 324);

@Injectable()
export class SessionsService {
  private readonly sessions = new Map<string, ChargingSession>();

  // OCPP StartTransaction
  start(stationId: string, connectorId: number, idTag: string, meterStartWh: number): ChargingSession {
    const s: ChargingSession = {
      id: randomUUID(),
      stationId,
      connectorId,
      idTag,
      meterStartWh,
      meterNowWh: meterStartWh,
      status: 'Charging',
      startedAt: new Date().toISOString(),
    };
    this.sessions.set(s.id, s);
    logger.info({ sessionId: s.id, stationId }, 'charging session started');
    return s;
  }

  // OCPP MeterValues
  meter(id: string, meterWh: number): ChargingSession {
    const s = this.get(id);
    if (s.status !== 'Charging') throw new ConflictException(`session ${id} is ${s.status}`);
    s.meterNowWh = Math.max(s.meterNowWh, meterWh);
    return s;
  }

  // OCPP StopTransaction -> 결제 승인 요청
  async stop(id: string, meterStopWh: number): Promise<ChargingSession> {
    const s = this.get(id);
    if (s.status !== 'Charging') throw new ConflictException(`session ${id} is ${s.status}`);
    s.meterNowWh = Math.max(s.meterNowWh, meterStopWh);
    const energyWh = s.meterNowWh - s.meterStartWh;
    const amountWon = Math.round((energyWh / 1000) * WON_PER_KWH);

    const res = await fetch(`${PAYMENT_URL}/payments`, {
      method: 'POST',
      headers: { 'content-type': 'application/json' },
      body: JSON.stringify({ sessionId: s.id, stationId: s.stationId, energyWh, amountWon }),
    });
    s.stoppedAt = new Date().toISOString();
    if (!res.ok) {
      s.status = 'PaymentFailed';
      logger.error({ sessionId: s.id, status: res.status }, 'payment request failed');
      throw new BadGatewayException(`payment failed with ${res.status}`);
    }
    const payment = (await res.json()) as { id: string };
    s.status = 'Finished';
    s.paymentId = payment.id;
    logger.info({ sessionId: s.id, paymentId: payment.id, energyWh, amountWon }, 'charging session finished');
    return s;
  }

  get(id: string): ChargingSession {
    const s = this.sessions.get(id);
    if (!s) throw new NotFoundException(`session ${id} not found`);
    return s;
  }
}
