# ADR 0001. 서비스 계측은 OTel Operator의 무코드 계측으로 한다

## 상황

서비스가 수십, 수백 개로 늘면 팀마다 SDK 버전과 설정이 달라지고, 계측이 없는 서비스가 생긴다. 플랫폼 팀이 원하는 건 "배포하자마자 기본 가시성이 있는 상태"다.

## 결정

- 앱 코드와 이미지에는 OpenTelemetry 의존성을 넣지 않는다.
- 네임스페이스마다 `Instrumentation` 리소스 하나를 두고, 파드에 `instrumentation.opentelemetry.io/inject-java: "true"` 같은 어노테이션 한 줄로 에이전트를 주입한다.
- 에이전트 버전, 전송 주소, 프로토콜, 샘플러는 `Instrumentation`이 정한다. 서비스 팀은 바꿀 필요가 없다.
- SLI는 계측이 표준으로 내는 `http.server.request.duration`에서 계산한다. Java와 Node가 같은 이름과 단위(초)를 쓰도록 Node에는 `OTEL_SEMCONV_STABILITY_OPT_IN=http`를 준다.

## 근거

- `make smoke`에서 코드 수정 없이 NestJS → Spring 호출이 한 트레이스로 이어지고, 결제 실패가 양쪽 스팬에 ERROR로 찍히는 것을 확인했다.
- 언어가 달라도 메트릭 이름이 같으니 SLO 정의를 템플릿처럼 복사할 수 있다.

## 감수하는 것

- 에이전트가 시작 시간과 메모리를 늘린다. 결제 서비스 메모리 limit을 768Mi로 잡았고, 잰 값은 파드당 약 +88 MiB이고 초당 20세션에서 p95 차이는 없었다([실험 4](../../experiments/tuning.md)). 시작 시간은 재지 않았다.
- 자동 계측은 비즈니스 맥락(충전소 ID, 결제 금액 구간)을 모른다. 필요한 곳만 나중에 SDK로 속성을 더한다.
- Node 자동 계측은 미들웨어마다 스팬을 만든다. 소켓·DNS 계측은 끄고, 나머지는 테일 샘플링으로 저장량을 줄인다.
- 운영에서는 단계적으로 켠다: 네임스페이스 하나 → 오버헤드 측정 → 확대. 에이전트 버전은 `Instrumentation`에서 고정해 한 번에 올린다.
