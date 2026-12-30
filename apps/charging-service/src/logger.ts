import pino from 'pino';

// 표준 출력 JSON 로그. 무코드 계측(pino 계측)이 켜져 있으면 trace_id, span_id가 자동으로 붙는다.
export const logger = pino({
  base: { service: 'charging-service' },
  messageKey: 'message',
  timestamp: pino.stdTimeFunctions.isoTime,
});
