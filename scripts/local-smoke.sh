#!/usr/bin/env bash
# 쿠버네티스 없이 무코드 계측을 확인하는 스모크 테스트.
# Operator가 하는 일(Java는 -javaagent, Node는 --require)을 그대로 흉내 내고,
# 작은 OTLP 수신기(scripts/otlp_sink.py)로 서비스 간 트레이스가 이어지는지 본다.
# 필요: JDK 21, Node 22, python3 (venv에 opentelemetry-proto 설치)
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-$ROOT/.smoke}"
AGENT_VERSION="${AGENT_VERSION:-2.34.0}"
mkdir -p "$WORK"; OUT="$WORK/otlp.jsonl"; : > "$OUT"

if [ ! -d "$WORK/venv" ]; then python3 -m venv "$WORK/venv"; "$WORK/venv/bin/pip" -q install opentelemetry-proto protobuf; fi
if [ ! -f "$WORK/opentelemetry-javaagent.jar" ]; then
  curl -sSfLo "$WORK/opentelemetry-javaagent.jar" \
    "https://repo.maven.apache.org/maven2/io/opentelemetry/javaagent/opentelemetry-javaagent/$AGENT_VERSION/opentelemetry-javaagent-$AGENT_VERSION.jar"
fi
(cd "$ROOT/apps/payment-service" && sh ./gradlew -q bootJar)
(cd "$ROOT/apps/charging-service" && npm install --no-audit --no-fund >/dev/null && npm run -s build)

pids=()
cleanup() { kill -9 "${pids[@]}" 2>/dev/null || true; }
trap cleanup EXIT

"$WORK/venv/bin/python" -I "$ROOT/scripts/otlp_sink.py" 14318 "$OUT" & pids+=($!)
export OTEL_EXPORTER_OTLP_ENDPOINT=http://127.0.0.1:14318 OTEL_EXPORTER_OTLP_PROTOCOL=http/protobuf OTEL_METRIC_EXPORT_INTERVAL=5000 OTEL_BSP_SCHEDULE_DELAY=1000
SERVER_PORT=18080 OTEL_SERVICE_NAME=payment-service java -javaagent:"$WORK/opentelemetry-javaagent.jar" \
  -jar "$ROOT/apps/payment-service/build/libs/payment-service-0.1.0.jar" > "$WORK/payment.log" 2>&1 & pids+=($!)
(cd "$ROOT/apps/charging-service" && OTEL_SERVICE_NAME=charging-service OTEL_SEMCONV_STABILITY_OPT_IN=http \
  OTEL_NODE_DISABLED_INSTRUMENTATIONS=net,dns PORT=13000 PAYMENT_URL=http://127.0.0.1:18080 \
  exec "$(node -p process.execPath)" --require @opentelemetry/auto-instrumentations-node/register dist/main.js > "$WORK/charging.log" 2>&1) & pids+=($!)

for _ in $(seq 1 60); do curl -sf localhost:18080/actuator/health >/dev/null && curl -sf localhost:13000/healthz >/dev/null && break; sleep 1; done

session() {
  local id; id=$(curl -s -XPOST localhost:13000/sessions -H 'content-type: application/json' \
    -d '{"stationId":"ST-0001","connectorId":1,"idTag":"TAG01","meterStartWh":0}' | python3 -c 'import sys,json;print(json.load(sys.stdin)["id"])')
  curl -s -o /dev/null -w "stop %{http_code}\n" -XPOST "localhost:13000/sessions/$id/stop" -H 'content-type: application/json' -d '{"meterStopWh":21000}'
}
for _ in 1 2 3; do session; done
curl -s -XPUT localhost:18080/admin/faults -H 'content-type: application/json' -d '{"errorRate":1.0,"latencyMs":0,"latencyRate":0}' >/dev/null
session   # 결제 장애 주입 → 502가 정상
sleep 12
python3 "$ROOT/scripts/summarize_otlp.py" "$OUT"
