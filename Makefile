# EV 충전 결제 관찰가능성 랩
# 맥북(Apple Silicon) + Docker Desktop(또는 OrbStack) 기준. 필요한 도구: docker, k3d, kubectl, helm, k6
#   brew install k3d kubectl helm k6
SHELL := /bin/bash
CLUSTER ?= obs-lab
OBS_NS  ?= observability
APP_NS  ?= apps
# Sloth CLI. 직접 설치했다면 SLOTH=sloth 로 바꾸고 경로도 맞춘다.
SLOTH   ?= docker run --rm -v $(CURDIR)/slo:/slo ghcr.io/slok/sloth:latest

.PHONY: help up down prereq cluster repos platform collectors images apps slo dashboards \
        grafana prom app-port load fault-on fault-slow fault-off smoke status versions

help: ## 명령 목록
	@grep -E '^[a-z-]+:.*##' $(MAKEFILE_LIST) | awk -F':.*## ' '{printf "  %-12s %s\n", $$1, $$2}'

up: prereq cluster repos platform collectors images apps slo dashboards status ## 처음부터 전부 올리기

prereq: ## 필요한 도구 확인
	@for c in docker k3d kubectl helm; do command -v $$c >/dev/null || { echo "없음: $$c (brew install $$c)"; exit 1; }; done
	@docker info >/dev/null 2>&1 || { echo "Docker가 실행 중이 아니에요"; exit 1; }
	@echo "도구 확인 완료"

cluster: ## k3d 클러스터 생성 (서버 1 + 워커 2)
	k3d cluster create --config cluster/k3d.yaml || echo "이미 있으면 건너뜀"
	kubectl config use-context k3d-$(CLUSTER)

repos:
	helm repo add prometheus-community https://prometheus-community.github.io/helm-charts --force-update
	helm repo add grafana-community https://grafana-community.github.io/helm-charts --force-update
	helm repo add open-telemetry https://open-telemetry.github.io/opentelemetry-helm-charts --force-update
	helm repo update

platform: ## Prometheus·Grafana·Alertmanager, Tempo, Loki, OTel Operator 설치
	kubectl create namespace $(OBS_NS) --dry-run=client -o yaml | kubectl apply -f -
	helm upgrade --install kps prometheus-community/kube-prometheus-stack --version 96.11.2 -n $(OBS_NS) -f platform/helm-values/kube-prometheus-stack.yaml --wait --timeout 10m
	helm upgrade --install tempo grafana-community/tempo --version 3.2.2 -n $(OBS_NS) -f platform/helm-values/tempo.yaml --wait
	helm upgrade --install loki grafana-community/loki --version 22.8.1 -n $(OBS_NS) -f platform/helm-values/loki.yaml --wait --timeout 10m
	helm upgrade --install otel-operator open-telemetry/opentelemetry-operator --version 0.132.0 -n $(OBS_NS) -f platform/helm-values/opentelemetry-operator.yaml --wait

collectors: ## Collector agent(DaemonSet) + gateway(Deployment)
	kubectl apply -f platform/otel/rbac.yaml
	kubectl apply -f platform/otel/collector-gateway.yaml -f platform/otel/collector-agent.yaml
	@sleep 5
	kubectl -n $(OBS_NS) rollout status deploy/otel-gateway-collector --timeout=3m
	kubectl -n $(OBS_NS) rollout status ds/otel-agent-collector --timeout=3m

images: ## 두 서비스 이미지 빌드 후 클러스터로 가져오기
	docker build -t payment-service:0.1.0 apps/payment-service
	docker build -t charging-service:0.1.0 apps/charging-service
	k3d image import payment-service:0.1.0 charging-service:0.1.0 -c $(CLUSTER)

apps: ## 앱 배포 (Instrumentation을 먼저 만들어야 주입된다)
	kubectl apply -f k8s/apps/00-namespace.yaml -f k8s/apps/10-instrumentation.yaml
	kubectl apply -f k8s/apps/20-payment-service.yaml -f k8s/apps/30-charging-service.yaml
	kubectl -n $(APP_NS) rollout status deploy/payment-service --timeout=5m
	kubectl -n $(APP_NS) rollout status deploy/charging-service --timeout=5m

slo: ## Sloth로 SLO 규칙 생성 후 적용
	@for f in slo/specs/*.yaml; do n=$$(basename $$f .yaml); \
	  $(SLOTH) generate -i /slo/specs/$$n.yaml -o /slo/generated/$$n.rules.yaml && echo "생성: slo/generated/$$n.rules.yaml"; done
	kubectl apply -f slo/generated/

dashboards: ## Grafana 대시보드 등록 (사이드카가 ConfigMap을 읽음)
	kubectl -n $(OBS_NS) create configmap dashboard-overview --from-file=dashboards/overview.json --dry-run=client -o yaml \
	  | kubectl label --local -f - grafana_dashboard=1 -o yaml | kubectl apply -f -

grafana: ## Grafana 열기 http://localhost:3000 (admin / admin)
	kubectl -n $(OBS_NS) port-forward svc/kps-grafana 3000:80

prom: ## Prometheus 열기 http://localhost:9090
	kubectl -n $(OBS_NS) port-forward svc/kps-prometheus 9090:9090

app-port: ## 충전 서비스를 http://localhost:8081 로 열기 (부하 테스트용)
	kubectl -n $(APP_NS) port-forward svc/charging-service 8081:3000

load: ## k6 부하 (RATE=초당 세션 수, DURATION=시간)
	k6 run -e BASE_URL=http://localhost:8081 -e RATE=$${RATE:-20} -e DURATION=$${DURATION:-5m} load/charging-flow.js

fault-on: ## 결제 30% 실패 주입 → 가용성 SLO 알림 시연
	bash scripts/fault.sh 0.3
fault-slow: ## 결제 절반 800ms 지연 → 지연 SLO 알림 시연
	bash scripts/fault.sh 0 800 0.5
fault-off: ## 장애 주입 끄기
	bash scripts/fault.sh 0

smoke: ## 쿠버네티스 없이 무코드 계측 확인 (JDK 21, Node 22, python3)
	bash scripts/local-smoke.sh

status: ## 파드 상태
	kubectl get pods -n $(OBS_NS) -o wide
	kubectl get pods -n $(APP_NS) -o wide

versions: ## 설치된 차트 버전 기록 (README에 고정 버전으로 적어 두기)
	helm list -A

down: ## 클러스터 삭제
	k3d cluster delete $(CLUSTER)
