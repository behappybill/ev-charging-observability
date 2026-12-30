# ADR 0002. Collector를 노드별 agent와 중앙 gateway 두 단으로 나눈다

## 상황

수만 개 컨테이너에서 텔레메트리를 유실 없이, 비용을 생각하며 모아야 한다. 앱이 백엔드(Tempo, Prometheus, Loki)로 바로 보내면 백엔드 주소와 장애가 앱까지 번지고, 샘플링이나 정제를 한곳에서 할 수 없다.

## 결정

- **agent (DaemonSet):** 앱에서 가장 가까운 곳에서 OTLP를 받는다. 쿠버네티스 메타데이터(`k8sattributes`, 자기 노드 파드만 watch)를 붙이고 묶어서 gateway로 보낸다. 상태를 갖는 일은 하지 않는다.
- **gateway (Deployment):** 테일 샘플링(에러·300ms 넘는 트레이스는 전부, 나머지는 20%), 고카디널리티 속성 삭제, 백엔드별 전송, 디스크 기반 전송 큐(`file_storage`)를 맡는다.
- 양쪽 모두 `memory_limiter`를 첫 프로세서로 둔다. 메모리가 차면 OOM으로 죽는 대신 데이터를 거절하고, 앱 SDK와 agent가 재시도한다.

## 근거

- 노드 수만큼 늘어나는 agent는 가볍게, 무거운 결정은 수를 조절할 수 있는 gateway에 몰아서 비용을 예측할 수 있다.
- 백엔드가 잠깐 죽어도 gateway 큐가 버틴다. Tempo를 2분 내렸을 때 전송 실패 없이 복구됐다([실험 2](../../experiments/tuning.md)). 메트릭을 보내는 `prometheusremotewrite`에는 디스크 큐를 걸지 않았다.

## 감수하는 것

- 테일 샘플링은 한 트레이스의 스팬이 같은 gateway에 모여야 한다. 지금은 gateway 1대라 문제없지만, 늘릴 때는 agent의 exporter를 `loadbalancing`(traceID 기준 라우팅)으로 바꿔야 한다.
- 이번 실습의 큐는 `emptyDir`이라 gateway 파드가 재시작하면 사라진다. 운영에서는 PVC를 쓰거나 Kafka 같은 버퍼를 앞에 둔다.
- 멀티 데이터센터 Active-Active에서는 데이터센터마다 gateway를 두고, 백엔드 장애 시 반대편으로 넘기는 경로가 필요하다. 이번 범위에서는 설계만 남긴다.
