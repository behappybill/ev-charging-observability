# 로컬 첫 실행에서 고친 것 (2026-12-29, Apple Silicon, Docker Desktop 29.10.2)

| 증상 | 원인 | 고친 것 |
|---|---|---|
| `make smoke`: 세션 생성 응답이 비어 JSONDecodeError, `charging.log`에 `Cannot find module '@opentelemetry/api'` | `auto-instrumentations-node`의 peer dependency(`api`, `core`)가 lockfile에 없었음 | `apps/charging-service`의 `devDependencies`에 둘을 추가하고 lockfile 재생성. `optionalDependencies`에 넣으면 lockfile에 기록되지 않았음. 이미지는 `--omit=dev`라 OTel 없음 |
| `grafana/tempo` 차트 deprecated, `grafana/loki`는 Enterprise Logs용으로 설명됨 | OSS 차트가 `grafana-community` 저장소로 이동 | Makefile 저장소 교체: tempo 3.2.2 (앱 3.1.2), loki 22.8.1 (앱 3.7.11) |
| Loki 설치 전 렌더링에서 `additional properties 'minio' not allowed` | loki 22.x 차트에서 키가 없어짐 | `platform/helm-values/loki.yaml`에서 `minio` 줄 삭제 |
| `make smoke`가 끝난 뒤에도 charging-service 프로세스가 남음 | 서브셸만 종료했고, node는 SIGTERM을 받아도 종료되지 않음 | 원인 하나 더: Volta의 `node`는 shim이라 `$!`가 실제 node가 아님. `scripts/local-smoke.sh`에서 실제 node 경로를 `exec`, 정리는 `kill -9`. 통과와 잔여 프로세스 없음 확인. 스모크 테스트는 전용 포트(13000, 18080, 14318)를 써서 `make grafana`를 켠 채로도 돌아감 |

차트 버전은 Makefile에 `--version`으로 고정했습니다.

## 실행 환경 메모

- `make smoke`는 JDK 21이 필요합니다. 기본 `java`가 17이면 `JAVA_HOME=$(/usr/libexec/java_home -v 21) PATH="$JAVA_HOME/bin:$PATH" make smoke` (두 변수는 `export` 후 실행).
- Helm 4.3.3, k3d 5.9.0 (k3s 1.36.4), Docker 메모리 약 7.6GB에서 올라갔습니다.

## 남겨 둔 것

- 로컬에서 본 SIGTERM 미종료는 클러스터에서는 재현되지 않았습니다(파드 삭제 3회 모두 1초 안팎, 유예 30초). 차이의 원인은 확인하지 않았습니다.
- Collector 로그의 alias deprecation 경고(`otlp`, `otlphttp`, `prometheusremotewrite`, `k8sattributes`). 지금은 동작합니다.
