#!/usr/bin/env bash
# 모든 payment-service 파드에 장애를 주입하거나 끈다. (파드마다 설정을 들고 있으므로 파드 IP로 하나씩 보낸다)
# 사용: bash scripts/fault.sh <errorRate 0~1> [latencyMs] [latencyRate 0~1]
#   bash scripts/fault.sh 0.3          # 결제 30% 실패
#   bash scripts/fault.sh 0 800 0.5    # 절반을 800ms 지연
#   bash scripts/fault.sh 0            # 끄기
set -euo pipefail
ERR="${1:?errorRate}"; LAT="${2:-0}"; LATR="${3:-0}"
NS=apps
CLIENT=$(kubectl -n $NS get pod -l app=charging-service -o jsonpath='{.items[0].metadata.name}')
for ip in $(kubectl -n $NS get pod -l app=payment-service -o jsonpath='{.items[*].status.podIP}'); do
  kubectl -n $NS exec "$CLIENT" -c app -- node -e "
    fetch('http://$ip:8080/admin/faults',{method:'PUT',headers:{'content-type':'application/json'},
      body:JSON.stringify({errorRate:$ERR,latencyMs:$LAT,latencyRate:$LATR})})
      .then(r=>r.text()).then(t=>console.log('$ip',t))"
done
