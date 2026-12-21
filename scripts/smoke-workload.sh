#!/usr/bin/env bash
# Smoke-test a running forge-api instance.
#
# Usage:
#   scripts/smoke-workload.sh [--url http://localhost:18080]
#
# The default URL matches the Docker and port-forward smoke flows in the Phase 1
# execution plan. The script asserts the default-disabled POST /chaos contract
# (HTTP 404) and exits non-zero on any mismatch.
set -euo pipefail

BASE_URL="http://localhost:18080"

while [ "$#" -gt 0 ]; do
  case "$1" in
    --url)
      [ "$#" -ge 2 ] || { echo "ERROR: --url requires a value" >&2; exit 2; }
      BASE_URL="${2%/}"
      shift 2
      ;;
    -h|--help)
      sed -n '2,12p' "$0"
      exit 0
      ;;
    *)
      echo "ERROR: unknown argument: $1" >&2
      exit 2
      ;;
  esac
done

command -v curl >/dev/null 2>&1 || { echo "ERROR: curl is required" >&2; exit 1; }
command -v jq >/dev/null 2>&1 || { echo "ERROR: jq is required" >&2; exit 1; }

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

echo "base_url=$BASE_URL"

health="$(curl -fsS "$BASE_URL/healthz")" || fail "/healthz did not return 2xx"
[ "$health" = "ok" ] || fail "/healthz body was '$health', expected 'ok'"
echo "OK: /healthz"

ready="$(curl -fsS "$BASE_URL/readyz")" || fail "/readyz did not return 2xx"
[ "$ready" = "ok" ] || fail "/readyz body was '$ready', expected 'ok'"
echo "OK: /readyz"

version_json="$(curl -fsS "$BASE_URL/version")" || fail "/version did not return 2xx"
printf '%s' "$version_json" | jq -e '.version and .commit' >/dev/null \
  || fail "/version JSON is missing version/commit"
echo "OK: /version version=$(printf '%s' "$version_json" | jq -r '.version') commit=$(printf '%s' "$version_json" | jq -r '.commit')"

index_html="$(curl -fsS "$BASE_URL/")" || fail "/ did not return 2xx"
case "$index_html" in
  *InfraForge*) ;;
  *) fail "/ status page does not contain InfraForge" ;;
esac
echo "OK: / status page"

metrics_out="$(curl -fsS "$BASE_URL/metrics")" || fail "/metrics did not return 2xx"
case "$metrics_out" in
  *forge_api_http_requests_total*) ;;
  *) fail "/metrics is missing forge_api_http_requests_total" ;;
esac
echo "OK: /metrics"

chaos_code="$(curl -sS -o /dev/null -w '%{http_code}' -X POST "$BASE_URL/chaos")" \
  || fail "POST /chaos request failed"
[ "$chaos_code" = "404" ] \
  || fail "POST /chaos returned HTTP $chaos_code, expected 404 (CHAOS_ENABLED must be false)"
echo "OK: POST /chaos disabled (404)"

echo "smoke_workload=passed"
