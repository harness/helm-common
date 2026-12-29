#!/usr/bin/env bash
# Smoke-test the harness-common library: template scenarios + helm-unittest.
# Exits 0 only if all pass. Requires helm and (for unittest) helm-unittest plugin.
set -euo pipefail
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CHART_DIR="${REPO_ROOT}/ci/test-chart"
VALUES_DIR="${CHART_DIR}/ci-values"
RELEASE_NAME="harness-common-test"

cd "$REPO_ROOT"
echo "Updating test chart dependencies (harness-common from file)..."
helm dependency update "$CHART_DIR"

run_scenario() {
  local name="$1"
  local values_file="$2"
  shift 2
  echo "  Scenario: $name (${values_file})"
  helm template "$RELEASE_NAME" "$CHART_DIR" -f "$values_file" "$@" >/dev/null
}

echo "Rendering scenarios..."
run_scenario "HPA"           "${VALUES_DIR}/hpa.yaml"
run_scenario "PDB"           "${VALUES_DIR}/pdb.yaml"
run_scenario "KEDA"          "${VALUES_DIR}/keda.yaml"
run_scenario "Ingress"       "${VALUES_DIR}/ingress.yaml"
run_scenario "Ingress (compatibilityHosts)" "${VALUES_DIR}/ingress-compatibility.yaml"
run_scenario "Ingress (excludeGlobalHosts)" "${VALUES_DIR}/ingress-exclude-global-hosts.yaml"
run_scenario "Ingress (when conditions)" "${VALUES_DIR}/ingress-when.yaml"
run_scenario "Gateway API (when conditions)" "${VALUES_DIR}/gateway-when.yaml"
run_scenario "VirtualService" "${VALUES_DIR}/virtualservice.yaml"
run_scenario "JFR"            "${VALUES_DIR}/jfr.yaml"
run_scenario "Gateway API (basic)" "${VALUES_DIR}/gateway-basic.yaml"
run_scenario "Gateway API (without Ingress)" "${VALUES_DIR}/gateway-only.yaml"
run_scenario "Gateway API (policies)" "${VALUES_DIR}/gateway-policies.yaml"
run_scenario "Gateway API (headers)" "${VALUES_DIR}/gateway-headers.yaml"
run_scenario "Gateway API (migration)" "${VALUES_DIR}/gateway-migration.yaml"
run_scenario "Gateway API (per-route overrides)" "${VALUES_DIR}/gateway-per-route-override.yaml"
run_scenario "Gateway API (grpcroute backendTraffic)" "${VALUES_DIR}/gateway-grpcroute-backendtraffic.yaml"
run_scenario "Gateway API (nil ingress)" "${VALUES_DIR}/gateway-nil-ingress.yaml"
run_scenario "Gateway API (duplicate filter)" "${VALUES_DIR}/gateway-duplicate-filter.yaml"
run_scenario "Gateway API (rewrite filter)" "${VALUES_DIR}/gateway-rewrite-filter.yaml"
run_scenario "Gateway API (upstreamHostOverride)" "${VALUES_DIR}/gateway-upstream-host.yaml"
run_scenario "Gateway API (pathType cascade)" "${VALUES_DIR}/gateway-pathtype-cascade.yaml"
run_scenario "Gateway API (Istio)" "${VALUES_DIR}/gateway-istio.yaml"
run_scenario "Gateway API (Istio migration guidance)" "${VALUES_DIR}/gateway-istio-migration.yaml"
run_scenario "smpSharedKubernetesSecrets" "${VALUES_DIR}/smp-shared-kubernetes-secrets.yaml"
run_scenario "smpSharedKubernetesSecrets (global.sharedSecrets.enabled=false)" "${VALUES_DIR}/smp-shared-kubernetes-secrets-disabled.yaml"
run_scenario "ExternalSecret (default apiVersion)" "${VALUES_DIR}/eso-api-version.yaml"
run_scenario "ExternalSecret (global apiVersion v1)" "${VALUES_DIR}/eso-api-version.yaml" --set global.externalSecrets.apiVersion=v1
run_scenario "Engine resources" "${VALUES_DIR}/engine-resources.yaml" --api-versions engine.harness.io/v1alpha1/Schedule
echo "  Scenario: smpSharedKubernetesSecrets (customer override) (${VALUES_DIR}/smp-shared-kubernetes-secrets.yaml + customer-override.yaml)"
helm template "$RELEASE_NAME" "$CHART_DIR" \
  -f "${VALUES_DIR}/smp-shared-kubernetes-secrets.yaml" \
  -f "${VALUES_DIR}/smp-shared-kubernetes-secrets-customer-override.yaml" >/dev/null
echo "All template scenarios passed."

echo ""
echo "Running helm-unittest..."
if helm unittest --help &>/dev/null; then
  helm unittest "$CHART_DIR"
else
  echo "  (helm-unittest plugin not installed; skipping. Install with: helm plugin install https://github.com/helm-unittest/helm-unittest)"
fi
