"""otlp_sink.py가 남긴 JSONL을 요약한다: 서비스 간 트레이스, 메트릭 이름, 로그 수."""
import collections, json, sys

recs = [json.loads(l) for l in open(sys.argv[1])]
spans = [r for r in recs if r["t"] == "span"]
by = collections.defaultdict(list)
for s in spans:
    by[s["trace"]].append(s)
cross = [t for t, v in by.items() if len({x["svc"] for x in v}) > 1]
print(f"트레이스 {len(by)}개 중 서비스 두 개를 건너간 트레이스 {len(cross)}개")
for t in cross[-1:]:
    print(f"예시 trace_id={t}")
    for s in sorted(by[t], key=lambda x: -x["ms"])[:6]:
        status = {0: "UNSET", 1: "OK", 2: "ERROR"}[s["status"]]
        print(f"  {s['svc']:<17} {s['name']:<32} {status:<6} {s['ms']:.1f}ms")
metrics = collections.defaultdict(set)
for r in recs:
    if r["t"] == "metric":
        metrics[r["svc"]].add(r["name"])
for svc, names in metrics.items():
    http = sorted(n for n in names if n.startswith("http."))
    print(f"메트릭 {svc}: {len(names)}종, HTTP {http}")
logs = collections.Counter(r["svc"] for r in recs if r["t"] == "log")
print(f"OTLP 로그: {dict(logs)}")
sys.exit(0 if cross else 1)
