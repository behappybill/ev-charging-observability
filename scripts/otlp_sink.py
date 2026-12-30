"""Minimal OTLP/HTTP protobuf sink: records spans, metric names and log records to a JSONL file."""
import json, sys, gzip
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from opentelemetry.proto.collector.trace.v1.trace_service_pb2 import ExportTraceServiceRequest
from opentelemetry.proto.collector.metrics.v1.metrics_service_pb2 import ExportMetricsServiceRequest
from opentelemetry.proto.collector.logs.v1.logs_service_pb2 import ExportLogsServiceRequest
OUT = sys.argv[2]
def res_name(r):
    for a in r.attributes:
        if a.key == "service.name": return a.value.string_value
class H(BaseHTTPRequestHandler):
    def log_message(self, *a): pass
    def do_POST(self):
        if self.headers.get("transfer-encoding", "").lower() == "chunked":
            body = b""
            while True:
                size = int(self.rfile.readline().strip(), 16)
                if size == 0:
                    self.rfile.readline(); break
                body += self.rfile.read(size); self.rfile.readline()
        else:
            body = self.rfile.read(int(self.headers.get("content-length", 0)))
        if self.headers.get("content-encoding") == "gzip": body = gzip.decompress(body)
        recs = []
        if self.path == "/v1/traces":
            m = ExportTraceServiceRequest(); m.ParseFromString(body)
            for rs in m.resource_spans:
                for ss in rs.scope_spans:
                    for s in ss.spans:
                        recs.append({"t": "span", "svc": res_name(rs.resource), "name": s.name, "kind": s.kind,
                                     "trace": s.trace_id.hex(), "span": s.span_id.hex(), "parent": s.parent_span_id.hex(),
                                     "status": s.status.code, "ms": (s.end_time_unix_nano - s.start_time_unix_nano) / 1e6})
        elif self.path == "/v1/metrics":
            m = ExportMetricsServiceRequest(); m.ParseFromString(body)
            for rm in m.resource_metrics:
                for sm in rm.scope_metrics:
                    for x in sm.metrics:
                        recs.append({"t": "metric", "svc": res_name(rm.resource), "name": x.name, "unit": x.unit})
        elif self.path == "/v1/logs":
            m = ExportLogsServiceRequest(); m.ParseFromString(body)
            for rl in m.resource_logs:
                for sl in rl.scope_logs:
                    for l in sl.log_records:
                        recs.append({"t": "log", "svc": res_name(rl.resource), "trace": l.trace_id.hex(), "body": l.body.string_value[:120]})
        with open(OUT, "a") as f:
            for r in recs: f.write(json.dumps(r, ensure_ascii=False) + "\n")
        self.send_response(200); self.send_header("content-type", "application/x-protobuf"); self.end_headers()
ThreadingHTTPServer(("127.0.0.1", int(sys.argv[1])), H).serve_forever()
