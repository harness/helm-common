#!/usr/bin/env bash
# Requires an existing cluster with Istio's GatewayClass and Gateway API CRDs.
set -euo pipefail
: "${KUBECONTEXT:?Set KUBECONTEXT explicitly to the test cluster context}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
NS="harness-istio-body-test-${RANDOM}"
TMP="$(mktemp -d)"
PF_PID=""
k() { kubectl --context "$KUBECONTEXT" "$@"; }
cleanup() {
  if [[ -n "$PF_PID" ]]; then kill "$PF_PID" 2>/dev/null || true; fi
  k delete namespace "$NS" --wait=false 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

k get namespace "$NS" >/dev/null 2>&1 && { echo "Namespace $NS already exists" >&2; exit 1; }
k create namespace "$NS"
cat >"$TMP/backend.yaml" <<EOF
apiVersion: v1
kind: ConfigMap
metadata: {name: echo-src, namespace: $NS}
data:
  server.py: |
    import json
    from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
    class H(BaseHTTPRequestHandler):
        def do_POST(self):
            size = 0
            if self.headers.get("content-length"):
                size = int(self.headers["content-length"])
                self.rfile.read(size)
            elif self.headers.get("transfer-encoding", "").lower() == "chunked":
                while True:
                    n = int(self.rfile.readline().strip().split(b";")[0], 16)
                    if n == 0:
                        self.rfile.readline()
                        break
                    self.rfile.read(n); self.rfile.read(2); size += n
            body = json.dumps({"path": self.path, "bytes": size}).encode()
            self.send_response(200)
            self.send_header("content-length", str(len(body)))
            self.end_headers(); self.wfile.write(body)
        def log_message(self, *args): pass
    ThreadingHTTPServer(("", 8080), H).serve_forever()
---
apiVersion: apps/v1
kind: Deployment
metadata: {name: echo, namespace: $NS}
spec:
  selector: {matchLabels: {app: echo}}
  template:
    metadata: {labels: {app: echo}}
    spec:
      containers:
        - name: echo
          image: python:3.12-alpine
          command: [python, /src/server.py]
          volumeMounts: [{name: src, mountPath: /src}]
      volumes: [{name: src, configMap: {name: echo-src}}]
---
apiVersion: v1
kind: Service
metadata: {name: echo, namespace: $NS}
spec:
  selector: {app: echo}
  ports: [{port: 8080, targetPort: 8080}]
---
apiVersion: gateway.networking.k8s.io/v1
kind: Gateway
metadata: {name: body-limit-gateway, namespace: $NS}
spec:
  gatewayClassName: istio
  listeners:
    - {name: http, protocol: HTTP, port: 80, hostname: body.example.com}
EOF
k apply -f "$TMP/backend.yaml"
k -n "$NS" rollout status deploy/echo --timeout=240s
k -n "$NS" rollout status deploy/body-limit-gateway-istio --timeout=300s

python3 - "$TMP/values.yaml" "$NS" <<'PY'
import sys, yaml
ns = sys.argv[2]
objects = []
for name in ("limited", "unlimited"):
    obj = {"name": name, "paths": [{"path": "/" + name, "backend": {"service": {"name": "echo", "port": 8080}}}]}
    if name == "limited":
        obj["annotations"] = {"nginx.ingress.kubernetes.io/client-max-body-size": "1k"}
    objects.append(obj)
values = {"global": {"ingress": {"enabled": False, "hosts": ["body.example.com"]},
    "gatewayAPI": {"enabled": False}, "istio": {"gatewayAPI": {"enabled": True,
    "parentRef": {"name": "body-limit-gateway", "namespace": ns}}}},
    "ingress": {"objects": objects}, "service": {"port": 8080}}
yaml.safe_dump(values, open(sys.argv[1], "w"))
PY
helm dependency update "$ROOT/ci/test-chart" >/dev/null
helm template body "$ROOT/ci/test-chart" --namespace "$NS" -f "$TMP/values.yaml" \
  --show-only templates/istio-gateway.yaml >"$TMP/routes.yaml"
k apply -f "$TMP/routes.yaml"
LOCAL_PORT="$(python3 -c 'import socket; s=socket.socket(); s.bind(("",0)); print(s.getsockname()[1]); s.close()')"
k -n "$NS" port-forward svc/body-limit-gateway-istio "$LOCAL_PORT:80" >"$TMP/pf.log" 2>&1 & PF_PID=$!
python3 - "$TMP" <<'PY'
import sys
from pathlib import Path
p = Path(sys.argv[1])
for name, size in (("small", 512), ("exact", 1024), ("over", 1025), ("large", 4096)):
    (p / name).write_bytes(b"x" * size)
PY
sleep 3
request() {
  local expected="$1" route_path="$2" payload="$3" chunked="${4:-yes}" code
  local headers=(-H 'Host: body.example.com' -H 'Content-Type: application/octet-stream')
  [[ "$chunked" == yes ]] && headers+=(-H 'Transfer-Encoding: chunked')
  code="$(curl --http1.1 -sS -o "$TMP/response" -w '%{http_code}' "${headers[@]}" \
    --data-binary "@$payload" "http://127.0.0.1:$LOCAL_PORT$route_path")"
  [[ "$code" == "$expected" ]] || { echo "$route_path: expected $expected, got $code" >&2; cat "$TMP/response"; exit 1; }
  echo "PASS $route_path $payload chunked=$chunked -> $code"
}
request 200 /limited "$TMP/small"
request 200 /limited "$TMP/exact"
request 413 /limited "$TMP/over"
request 413 /limited "$TMP/large"
request 413 /limited "$TMP/large" no
request 200 /unlimited "$TMP/large"
echo "All Istio body-size runtime checks passed"
