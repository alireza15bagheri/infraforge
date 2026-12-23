#!/usr/bin/env bash
# Repeatable Phase 1 gate verification for InfraForge.
#
# Checks the kind cluster/context, node readiness, forge-dev restricted Pod
# Security labels, forge-api Deployment readiness, absence of :latest image
# references in manifests, and the port-forward endpoint contract. Exits
# non-zero on the first failed check and always stops the port-forward.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
cd "$REPO_ROOT"

CONTEXT="kind-infraforge"
NODE_NAME="infraforge-control-plane"
NAMESPACE="forge-dev"
DEPLOYMENT="forge-api"
PF_PORT="18080"
API_WAIT_ATTEMPTS=90
PF_WAIT_ATTEMPTS=60
PF_PID=""
PF_LOG=""

usage() {
  cat <<'EOF'
Usage: scripts/verify-phase-1.sh

Verifies the Phase 1 baseline against the running local kind cluster:
  - current context is kind-infraforge and the API server /readyz is ok
  - node infraforge-control-plane is Ready
  - namespace forge-dev is Active with restricted PSS enforce/audit/warn labels
  - deployment forge-api in forge-dev is rolled out and ready
  - no :latest image reference exists in platform/ or workloads/ manifests
  - port-forward endpoints /healthz, /readyz, /version, and / pass, and
    scripts/smoke-workload.sh passes (including /metrics and /chaos 404)

The script is non-destructive, waits for the cluster after a WSL/Docker
restart, and stops its port-forward on exit.
EOF
}

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

cleanup() {
  if [ -n "$PF_PID" ] && kill -0 "$PF_PID" 2>/dev/null; then
    kill "$PF_PID" 2>/dev/null || true
    wait "$PF_PID" 2>/dev/null || true
  fi
  if [ -n "$PF_LOG" ] && [ -f "$PF_LOG" ]; then
    rm -f "$PF_LOG"
  fi
}

trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  '')
    ;;
  *)
    printf 'ERROR: unknown argument: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac
if [ "$#" -gt 1 ]; then
  printf 'ERROR: expected no arguments\n' >&2
  usage >&2
  exit 2
fi

for cmd in git kubectl curl jq; do
  command -v "$cmd" >/dev/null 2>&1 || fail "required command not found: $cmd"
done

print_header() {
  local os_name ram_mib="unknown" mem_kb docker_ver="not installed"
  local kubectl_ver jq_ver curl_ver git_ver repo_state status_out

  if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    os_name="$(. /etc/os-release && printf '%s' "${PRETTY_NAME:-unknown}")"
  else
    os_name="$(uname -s 2>/dev/null || printf 'unknown')"
  fi
  if [ -r /proc/meminfo ]; then
    mem_kb="$(awk '/^MemTotal:/ {print $2; exit}' /proc/meminfo)"
    if [ -n "$mem_kb" ]; then
      ram_mib="$(awk -v kb="$mem_kb" 'BEGIN {printf "%.0f", kb / 1024}')"
    fi
  fi
  if command -v docker >/dev/null 2>&1; then
    docker_ver="$(docker --version 2>/dev/null | sed -E 's/^Docker version ([^,]+).*/\1/' || true)"
    [ -n "$docker_ver" ] || docker_ver="unknown"
  fi
  kubectl_ver="$(kubectl version --client -o json 2>/dev/null | jq -r '.clientVersion.gitVersion // empty' 2>/dev/null || true)"
  [ -n "$kubectl_ver" ] || kubectl_ver="unknown"
  jq_ver="$(jq --version 2>/dev/null | sed 's/^jq-//' || true)"
  [ -n "$jq_ver" ] || jq_ver="unknown"
  curl_ver="$(curl --version 2>/dev/null | awk 'NR==1 {print $2}' || true)"
  [ -n "$curl_ver" ] || curl_ver="unknown"
  git_ver="$(git --version 2>/dev/null | awk '{print $3}' || true)"
  [ -n "$git_ver" ] || git_ver="unknown"

  status_out="$(git status --porcelain --untracked-files=all 2>/dev/null || true)"
  if [ -z "$status_out" ]; then
    repo_state="clean"
  else
    repo_state="dirty ($(printf '%s\n' "$status_out" | awk 'END {print NR}') uncommitted path(s))"
  fi

  printf '# InfraForge Phase 1 gate verification\n'
  printf 'Commit: %s\n' "$(git rev-parse HEAD)"
  printf 'Date (UTC): %s\n' "$(date -u +%Y-%m-%dT%H:%M:%SZ)"
  printf 'Environment: %s; %s %s %s; RAM %s MiB; Docker %s; kubectl %s; git %s; jq %s; curl %s\n' \
    "$os_name" "$(uname -s)" "$(uname -r)" "$(uname -m)" "$ram_mib" \
    "$docker_ver" "$kubectl_ver" "$git_ver" "$jq_ver" "$curl_ver"
  printf 'Repository state: %s\n' "$repo_state"
  printf 'Command: bash scripts/verify-phase-1.sh\n'
  printf 'Expected: context kind-infraforge; API /readyz ok; node Ready; forge-dev restricted PSS labels; forge-api rollout ready; no :latest manifests; port-forward endpoints pass\n'
  printf 'Observed:\n'
}

print_header

current_context="$(kubectl config current-context 2>/dev/null || true)"
[ "$current_context" = "$CONTEXT" ] || fail "current kubectl context is '${current_context:-none}', expected $CONTEXT"
echo "OK: current context is $CONTEXT"

api_ready=0
for _ in $(seq 1 "$API_WAIT_ATTEMPTS"); do
  api_status="$(kubectl --context "$CONTEXT" get --raw='/readyz' 2>/dev/null || true)"
  if [ "$api_status" = "ok" ]; then
    api_ready=1
    break
  fi
  sleep 2
done
if [ "$api_ready" -ne 1 ]; then
  kubectl --context "$CONTEXT" get --raw='/readyz' 2>&1 | head -n 5 >&2 || true
  fail "Kubernetes API server /readyz did not return ok within $((API_WAIT_ATTEMPTS * 2))s"
fi
echo "OK: API server /readyz=ok"

kubectl --context "$CONTEXT" wait --for=condition=Ready "node/$NODE_NAME" --timeout=180s >/dev/null \
  || fail "node $NODE_NAME did not become Ready within 180s"
node_version="$(kubectl --context "$CONTEXT" get node "$NODE_NAME" -o jsonpath='{.status.nodeInfo.kubeletVersion}')"
echo "OK: node $NODE_NAME Ready ($node_version)"

ns_json="$(kubectl --context "$CONTEXT" get namespace "$NAMESPACE" -o json 2>/dev/null)" \
  || fail "namespace $NAMESPACE not found"
ns_phase="$(printf '%s' "$ns_json" | jq -r '.status.phase // ""')"
[ "$ns_phase" = "Active" ] || fail "namespace $NAMESPACE phase is '$ns_phase', expected Active"
for label_key in enforce audit warn; do
  label_value="$(printf '%s' "$ns_json" | jq -r --arg k "pod-security.kubernetes.io/$label_key" '.metadata.labels[$k] // ""')"
  [ "$label_value" = "restricted" ] \
    || fail "namespace $NAMESPACE label pod-security.kubernetes.io/$label_key is '${label_value}', expected restricted"
done
echo "OK: namespace $NAMESPACE Active with restricted PSS labels (enforce/audit/warn)"

kubectl --context "$CONTEXT" -n "$NAMESPACE" rollout status "deploy/$DEPLOYMENT" --timeout=180s \
  || fail "deployment $DEPLOYMENT did not finish rolling out"
kubectl --context "$CONTEXT" -n "$NAMESPACE" wait --for=condition=Ready \
  pod -l "app.kubernetes.io/name=$DEPLOYMENT" --timeout=180s >/dev/null \
  || fail "pod for deployment $DEPLOYMENT did not become Ready within 180s"
deploy_json="$(kubectl --context "$CONTEXT" -n "$NAMESPACE" get "deploy/$DEPLOYMENT" -o json)"
spec_replicas="$(printf '%s' "$deploy_json" | jq -r '.spec.replicas // 0')"
ready_replicas="$(printf '%s' "$deploy_json" | jq -r '.status.readyReplicas // 0')"
[ "$spec_replicas" -ge 1 ] || fail "deployment $DEPLOYMENT spec.replicas is '$spec_replicas', expected >= 1"
[ "$ready_replicas" = "$spec_replicas" ] \
  || fail "deployment $DEPLOYMENT readyReplicas is $ready_replicas, expected $spec_replicas"
deploy_image="$(printf '%s' "$deploy_json" | jq -r '.spec.template.spec.containers[0].image // ""')"
echo "OK: deployment $DEPLOYMENT ready ($ready_replicas/$spec_replicas, image=$deploy_image)"

manifest_count=0
manifest_files=()
while IFS= read -r manifest_file; do
  manifest_files+=("$manifest_file")
  manifest_count=$((manifest_count + 1))
done < <(find platform workloads -type f \( -name '*.yaml' -o -name '*.yml' \) 2>/dev/null | LC_ALL=C sort)
[ "$manifest_count" -gt 0 ] || fail "no YAML manifests found under platform/ or workloads/"
latest_matches="$(grep -nHE ':latest([^[:alnum:]_-]|$)' "${manifest_files[@]}" || true)"
if [ -n "$latest_matches" ]; then
  printf '%s\n' "$latest_matches" >&2
  fail "found floating :latest image reference in manifests"
fi
echo "OK: no :latest image references in $manifest_count manifest(s)"

if command -v ss >/dev/null 2>&1; then
  if ss -ltnH 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${PF_PORT}$"; then
    fail "localhost:${PF_PORT} is already in use before port-forward"
  fi
fi

PF_LOG="$(mktemp "${TMPDIR:-/tmp}/infraforge-verify-phase-1-pf.XXXXXX")"
kubectl --context "$CONTEXT" -n "$NAMESPACE" port-forward "svc/$DEPLOYMENT" "${PF_PORT}:80" >"$PF_LOG" 2>&1 &
PF_PID=$!

pf_ready=0
for _ in $(seq 1 "$PF_WAIT_ATTEMPTS"); do
  if ! kill -0 "$PF_PID" 2>/dev/null; then
    cat "$PF_LOG" >&2 || true
    fail "port-forward exited before becoming ready"
  fi
  if curl -fsS --max-time 2 "http://localhost:${PF_PORT}/healthz" >/dev/null 2>&1; then
    pf_ready=1
    break
  fi
  sleep 1
done
if [ "$pf_ready" -ne 1 ]; then
  cat "$PF_LOG" >&2 || true
  fail "port-forward did not become ready on localhost:${PF_PORT} within ${PF_WAIT_ATTEMPTS}s"
fi
echo "OK: port-forward ready on localhost:${PF_PORT}"

health="$(curl -fsS "http://localhost:${PF_PORT}/healthz")" || fail "/healthz request failed through port-forward"
[ "$health" = "ok" ] || fail "/healthz body was '$health', expected 'ok'"
ready="$(curl -fsS "http://localhost:${PF_PORT}/readyz")" || fail "/readyz request failed through port-forward"
[ "$ready" = "ok" ] || fail "/readyz body was '$ready', expected 'ok'"
version_json="$(curl -fsS "http://localhost:${PF_PORT}/version")" || fail "/version request failed through port-forward"
printf '%s' "$version_json" | jq -e '.version and .commit' >/dev/null \
  || fail "/version JSON is missing version/commit"
version="$(printf '%s' "$version_json" | jq -r '.version')"
index_html="$(curl -fsS "http://localhost:${PF_PORT}/")" || fail "/ request failed through port-forward"
case "$index_html" in
  *InfraForge*) ;;
  *) fail "/ status page does not contain InfraForge" ;;
esac
echo "OK: port-forward /healthz, /readyz, /version ($version), and / status page"

bash "$SCRIPT_DIR/smoke-workload.sh" --url "http://localhost:${PF_PORT}" \
  || fail "scripts/smoke-workload.sh failed against port-forward"

kill "$PF_PID" 2>/dev/null || true
wait "$PF_PID" 2>/dev/null || true
PF_PID=""

port_released=0
for _ in $(seq 1 10); do
  if command -v ss >/dev/null 2>&1; then
    if ! ss -ltnH 2>/dev/null | awk '{print $4}' | grep -Eq "[:.]${PF_PORT}$"; then
      port_released=1
      break
    fi
  elif ! curl -fsS --max-time 1 "http://localhost:${PF_PORT}/healthz" >/dev/null 2>&1; then
    port_released=1
    break
  fi
  sleep 1
done
[ "$port_released" -eq 1 ] || fail "port-forward did not release localhost:${PF_PORT}"
echo "OK: port-forward stopped and localhost:${PF_PORT} released"

echo "verify_phase_1=passed"
