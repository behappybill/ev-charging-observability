# 실행 가이드

맥북(Apple Silicon)에서 처음부터 끝까지 돌리는 순서입니다.

## 0. 준비

```bash
brew install k3d kubectl helm k6
# Docker Desktop 또는 OrbStack 실행. Docker Desktop이면 Settings > Resources에서 메모리 10GB 이상
```

쿠버네티스 없이 계측부터 확인하고 싶으면 JDK 21, Node 22, python3가 있는 상태에서:

```bash
make smoke
```

"서비스 두 개를 건너간 트레이스"가 1개 이상 나오면 통과예요. 마지막 세션은 결제 장애를 일부러 넣었기 때문에 `stop 502`가 정상입니다.

## 1. 한 번에 올리기

```bash
make up        # 클러스터 → 관찰가능성 스택 → Collector → 이미지 → 앱 → SLO → 대시보드
make versions  # 설치된 차트 버전을 README의 버전 표에 옮겨 적기
```

단계별로 나눠 돌릴 때 순서는 `cluster → repos → platform → collectors → images → apps → slo → dashboards`예요. `apps`보다 `collectors`가 먼저여야 하고, `apps` 안에서도 Instrumentation이 파드보다 먼저 만들어져야 계측이 주입됩니다.

주입이 됐는지는 이렇게 확인해요.

```bash
kubectl -n apps get pod -l app=payment-service -o jsonpath='{.items[0].spec.initContainers[*].name}'
# opentelemetry-auto-instrumentation-java 가 보이면 성공
```

## 2. 화면 열기 (터미널 탭을 나눠서)

```bash
make grafana    # http://localhost:3000  (admin / admin)
make app-port   # http://localhost:8081  충전 서비스
make prom       # http://localhost:9090  (필요할 때만)
```

## 3. 트래픽과 확인

```bash
RATE=20 DURATION=10m make load
```

- Grafana > Dashboards > "EV 충전 결제 · 서비스와 SLO 개요"
- p95 지연 패널의 점(exemplar)을 누르면 그 요청의 트레이스로 이동
- Explore > Tempo에서 `service.name = charging-service` 검색 → 트레이스 → "Logs for this span"으로 Loki 이동
- Explore > Tempo > Service Graph에서 charging-service → payment-service 연결 확인

## 4. 장애 시나리오

| 시나리오 | 명령 | 기대 결과 |
|---|---|---|
| 결제 30% 실패 | `make fault-on` | 몇 분 안에 `PaymentApproveAvailabilityBurn`(critical)과 `ChargingStopAvailabilityBurn`이 Alertmanager에 뜸. 에러 트레이스는 테일 샘플링에서 전부 남음 |
| 결제 절반 800ms 지연 | `make fault-slow` | `PaymentApproveLatencyBurn` 알림, p95 패널 상승, 느린 트레이스 보존 |
| 복구 | `make fault-off` | burn rate가 1 아래로 내려가고 알림 해제 |
| Tempo 중단 중 유실 | `kubectl -n observability scale statefulset tempo --replicas=0`, 2분 뒤 다시 1 | gateway 큐(`otelcol_exporter_queue_size`)가 찼다가 비워지고, 중단 구간 트레이스가 나중에 조회됨 |

Alertmanager는 `kubectl -n observability port-forward svc/kps-alertmanager 9093:9093` 후 http://localhost:9093 에서 봅니다.

## 5. 정리

```bash
make down
```

## 자주 막히는 곳

- **파드에 계측이 안 들어감:** Instrumentation보다 Deployment가 먼저 만들어졌을 때예요. `kubectl -n apps rollout restart deploy`로 파드를 다시 만듭니다.
- **Prometheus에 앱 메트릭이 없음:** gateway 로그에서 remote write 오류를 봅니다. `kubectl -n observability logs deploy/otel-gateway-collector`
- **SLO 쿼리가 비어 있음:** Prometheus에서 `http_server_request_duration_seconds_count`를 검색해 `job` 값이 `payment-service`로 끝나는지 봅니다. 이름이 다르면 slo/specs의 `job=~` 정규식을 맞춰요.
- **Sloth 이미지가 안 받아짐:** `brew install sloth`가 안 되면 GitHub 릴리스의 바이너리를 쓰고 `make slo SLOTH=sloth`로 실행해요. 이때는 Makefile의 `/slo/...` 경로를 `slo/...`로 바꿔야 합니다.
- **차트 이름이나 값이 바뀜:** 차트 버전에 따라 values 키가 달라질 수 있어요. `make versions`로 버전을 기록하고, 오류가 난 차트만 `helm show values`로 확인합니다.
