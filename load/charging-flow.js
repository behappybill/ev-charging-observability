// k6 부하: 충전 시작 → 미터값 2회 → 종료(결제). 초당 RATE개 세션을 일정하게 만든다.
// 실행: k6 run -e BASE_URL=http://localhost:8081 -e RATE=20 -e DURATION=5m load/charging-flow.js
import http from 'k6/http';
import { check } from 'k6';

const BASE = __ENV.BASE_URL || 'http://localhost:8081';
const params = { headers: { 'Content-Type': 'application/json' } };

export const options = {
  scenarios: {
    sessions: {
      executor: 'constant-arrival-rate',
      rate: Number(__ENV.RATE || 20),
      timeUnit: '1s',
      duration: __ENV.DURATION || '5m',
      preAllocatedVUs: 50,
      maxVUs: 200,
    },
  },
  thresholds: {
    'http_req_failed{step:stop}': ['rate<0.01'],
    'http_req_duration{step:stop}': ['p(95)<300'],
  },
};

export default function () {
  const station = `ST-${String(Math.floor(Math.random() * 500)).padStart(4, '0')}`;
  const start = http.post(`${BASE}/sessions`, JSON.stringify({
    stationId: station, connectorId: 1, idTag: `TAG-${__VU}`, meterStartWh: 0,
  }), { ...params, tags: { step: 'start' } });
  if (!check(start, { 'started': (r) => r.status === 201 })) return;
  const id = start.json('id');

  http.post(`${BASE}/sessions/${id}/meter`, JSON.stringify({ meterWh: 7000 }), { ...params, tags: { step: 'meter' } });
  http.post(`${BASE}/sessions/${id}/meter`, JSON.stringify({ meterWh: 14000 }), { ...params, tags: { step: 'meter' } });
  const stop = http.post(`${BASE}/sessions/${id}/stop`, JSON.stringify({ meterStopWh: 21000 }), { ...params, tags: { step: 'stop' } });
  check(stop, { 'stopped and paid': (r) => r.status === 200 });
}
