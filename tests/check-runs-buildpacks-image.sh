#!/usr/bin/env bash
# The app image is built with Cloud Native Buildpacks (paruff/fawkes#3220), with a JDK so the app can attach the
# OpenTelemetry agent itself (paruff/java-fawkes-path#10). The pod must:
# - run as the builder's CNB user and group, 1001, which own the app under /workspace and the JVM under /layers;
# - set the OpenTelemetry exporter settings the Dockerfile image used to set, since the agent sends to the
#   collector's gRPC port 4317 and defaults to http/protobuf;
# - give the JVM room: the Java buildpack sizes heap, metaspace, code cache and thread stacks from the memory limit;
# - allow a slower start while the agent attaches, before the liveness probe can restart the pod.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."

python3 - <<'PY'
import sys, yaml
docs = [d for d in yaml.safe_load_all(open("base/deployment.yaml")) if d]
rollout = next(d for d in docs if d["kind"] == "Rollout")
pod = rollout["spec"]["template"]["spec"]
(container,) = pod["containers"]
env = {e["name"]: e.get("value") for e in container.get("env", [])}
checks = {
    "runs as user and group 1001": {k: pod["securityContext"].get(k) for k in ("runAsUser", "runAsGroup", "fsGroup")}
    == {"runAsUser": 1001, "runAsGroup": 1001, "fsGroup": 1001}
    and pod["securityContext"].get("runAsNonRoot") is True,
    "exports traces over gRPC only": env.get("OTEL_EXPORTER_OTLP_PROTOCOL") == "grpc"
    and env.get("OTEL_METRICS_EXPORTER") == "none"
    and env.get("OTEL_LOGS_EXPORTER") == "none"
    and env.get("OTEL_SERVICE_NAME") == "java-fawkes-path",
    "has a 1Gi memory limit": container["resources"]["limits"]["memory"] == "1Gi",
    "allows up to 3 minutes to start": container.get("startupProbe", {}).get("httpGet", {}).get("path")
    == "/actuator/health/liveness"
    and container["startupProbe"]["periodSeconds"] * container["startupProbe"]["failureThreshold"] >= 180,
}
failed = [name for name, ok in checks.items() if not ok]
for name, ok in checks.items():
    print(f"{'PASS' if ok else 'FAIL'} [base/deployment.yaml] the app {name}")
sys.exit(1 if failed else 0)
PY
