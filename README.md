# EV 충전 결제 관찰가능성 랩

> 쿠버네티스 위에서 OpenTelemetry 무코드 계측, 2단 Collector 파이프라인, SLO 기반 알림을 직접 만들고 숫자로 튜닝해 본 프로젝트입니다.

8년 넘게 백엔드를 만들면서 장애가 나면 로그를 뒤지고, 대시보드를 새로 만들고, 알림 소음에 지치는 일을 반복했습니다. 이 프로젝트는 그 경험을 거꾸로 뒤집어서 "서비스 팀이 아무것도 하지 않아도 배포 직후부터 보이는 상태"를 플랫폼 쪽에서 어떻게 만들 수 있는지 확인하려고 시작했습니다.

## 한눈에 보기

```
 [charging-service]  NestJS, OCPP StartTransaction/StopTransaction 흉내
        │  HTTP (traceparent 자동 전파)
        ▼
 [payment-service]   Kotlin + Spring Boot 4, 결제 승인
        │
        │  OTLP  ← 코드 수정 없음. 파드 어노테이션 한 줄로 Operator가 에이전트 주입
        ▼
 [otel-agent]  DaemonSet, 노드마다 1개
   memory_limiter → k8sattributes → batch
        │  OTLP/gRPC
        ▼
 [otel-gateway]  Deployment
   memory_limiter → tail_sampling / 카디널리티 정리 → batch → 디스크 큐
        ├─ traces  → Tempo ──(service graph)──┐
        ├─ metrics → Prometheus (remote write) ◄┘ → Sloth SLO 규칙 → Alertmanager
        └─ logs    → Loki (OTLP)
                         │
                    Grafana: 메트릭 exemplar → 트레이스 → 로그를 한 번에 이동
```

## 보여주고 싶은 것

1. **무코드 계측을 표준으로 삼는 방법.** 앱 이미지에 OpenTelemetry 의존성이 하나도 없습니다. `Instrumentation` 리소스가 에이전트 버전, 전송 주소, 샘플러를 정하고, 서비스 팀은 어노테이션 한 줄만 답니다. Java와 Node가 같은 이름의 HTTP 메트릭을 내도록 맞춰서 SLO 정의를 서비스마다 복사해 쓸 수 있게 했습니다. ([ADR 0001](docs/adr/0001-zero-code-instrumentation.md))
2. **유실과 비용을 같이 보는 파이프라인.** 가벼운 agent와 무거운 결정을 맡는 gateway로 나눴습니다. 에러와 느린 트레이스는 전부 남기고 정상 트레이스는 20%만 남기며, 트레이스와 로그는 백엔드가 잠깐 죽어도 gateway의 디스크 큐에 쌓였다가 전송됩니다. ([ADR 0002](docs/adr/0002-collector-agent-gateway.md))
3. **사용자 여정 기준 SLO.** 결제 승인 가용성·지연, 충전 종료 가용성 SLO를 정의 파일로 관리하고, 멀티 윈도우 burn-rate로 알립니다. 장애를 일부러 넣어 알림이 실제로 울리는 것까지 확인합니다. ([ADR 0003](docs/adr/0003-slo-with-sloth.md))
4. **숫자로 하는 튜닝.** 같은 부하에서 설정 하나씩 바꿔 처리량, 유실, 메모리, 수신량을 잰 표를 남겼습니다. ([experiments/tuning.md](experiments/tuning.md))

## 결과

> 로컬 k3d(서버 1, 워커 2)에서 설정별 1회 잰 값입니다. 조건은 [실험 기록](experiments/tuning.md)에 있습니다.

- 충전 → 결제 트레이스에서 바로 연 로그

  ![실패한 충전 종료 트레이스](docs/images/trace-error.png)
  ![트레이스에서 연 로그](docs/images/trace-to-logs.png)
- `make fault-on`(결제 30% 실패, 초당 10세션) 후 critical 알림까지: 결제 승인 약 30초, 충전 종료 약 60초. 장애 직전 정상 트래픽이 약 1분뿐인 새 클러스터에서 잰 값이라, 긴 창(1시간)에 정상 요청이 쌓여 있으면 더 오래 걸립니다.

  ![장애 중 대시보드](docs/images/dashboard-fault.png)
  ![Alertmanager](docs/images/alertmanager.png)
- 테일 샘플링 전후 Tempo 수신량(초당 50세션, 5분): 129 MiB → 47 MiB (64% 감소), 에러 트레이스 보존율 100% (표본 300건). 대신 gateway 메모리는 159 → 232 MiB ([실험 기록](experiments/tuning.md))
- Tempo를 2분 내렸을 때(초당 50세션): gateway 큐 최대 75/1,000 배치, 전송 실패 0, 중단 중 에러 트레이스는 복구 뒤 표본 300건 모두 조회
- 결제 서비스에 Java 에이전트를 붙였을 때(초당 20세션): 파드 메모리 293 → 381 MiB (+88 MiB), p95 지연 64.9 → 64.8ms (차이 없음)

## 바로 돌려 보기

```bash
brew install k3d kubectl helm k6    # Docker Desktop 또는 OrbStack 필요
make smoke                          # 쿠버네티스 없이 계측만 먼저 확인
make up                             # 클러스터와 전체 스택
make grafana                        # http://localhost:3000 (admin / admin)
make app-port & RATE=20 make load   # 트래픽
make fault-on                       # 결제 30% 실패 → SLO 알림
```

자세한 순서와 막히는 곳은 [실행 가이드](docs/run-guide.md)에 있습니다.

## 폴더 구성

| 경로 | 내용 |
|---|---|
| `apps/` | 충전 세션 서비스(NestJS), 결제 서비스(Kotlin Spring). OTel 의존성 없음 |
| `platform/helm-values/` | kube-prometheus-stack, Tempo, Loki, OTel Operator 설정 |
| `platform/otel/` | Collector agent·gateway 정의와 권한 |
| `k8s/apps/` | Instrumentation과 앱 배포 |
| `slo/specs/` | SLO 정의. `make slo`가 `slo/generated/`에 규칙을 만듦 |
| `dashboards/` | Grafana 개요 대시보드 (RED, SLO 예산, 파이프라인 상태, 로그) |
| `load/` | k6 부하 시나리오 |
| `scripts/` | 스모크 테스트, 장애 주입 |
| `docs/` | 실행 가이드, 설계 결정 기록(ADR), 실행하며 고친 것 |

## 사용한 버전

| 구성 요소 | 버전 |
|---|---|
| OpenTelemetry Java 에이전트 | 2.34.0 |
| @opentelemetry/auto-instrumentations-node (스모크 테스트) | 0.85.0 |
| Spring Boot / Kotlin | 4.2.1 / 2.4.21 |
| NestJS / Node | 10.4 / 22 |
| kube-prometheus-stack / Tempo / Loki / OTel Operator 차트 | 96.11.2 / 3.2.2 / 22.8.1 / 0.132.0 |

## 설계에서 일부러 뺀 것과 다음 단계

- **charging-service 수평 확장:** 충전 세션을 파드 메모리에 두기 때문에 `replicas: 1`로 둡니다. 2개로 띄우면 시작과 종료 요청이 서로 다른 파드로 가서 404가 납니다. 늘리려면 세션을 Redis나 DB 같은 외부 저장소로 옮겨야 합니다.
- **gateway 수평 확장:** agent를 `loadbalancing` exporter로 바꿔 같은 트레이스가 같은 gateway로 가게 해야 합니다.
- **버퍼와 멀티 데이터센터:** Kafka를 앞에 두고 데이터센터별 gateway, 장애 시 반대편 백엔드로 넘기는 경로.
- **SLO 오퍼레이터:** CRD 하나로 SLO 규칙, 대시보드, 계측 어노테이션까지 만드는 Go 오퍼레이터.
- **AI 장애 분석:** 알림이 오면 Tempo·Loki·Prometheus API를 도구로 쓰는 에이전트가 원인 후보와 근거를 정리. 장애를 일부러 넣은 사례로 정답률을 잽니다.
- **로그 개인정보 마스킹:** 금융 도메인이라면 gateway에서 카드번호, 계좌번호 패턴을 지우는 처리가 먼저 들어가야 합니다.
