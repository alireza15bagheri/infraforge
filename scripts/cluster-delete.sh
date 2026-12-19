#!/usr/bin/env bash
# Delete the InfraForge kind cluster after verifying the current kubectl context.
set -euo pipefail

CLUSTER_NAME="infraforge"
EXPECTED_CONTEXT="kind-${CLUSTER_NAME}"

usage() {
  cat <<'EOF'
Usage: scripts/cluster-delete.sh --yes

Deletes only the kind cluster "infraforge". Requires --yes and refuses unless
the current kubectl context is exactly "kind-infraforge".
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

if [ "${1:-}" = "-h" ] || [ "${1:-}" = "--help" ]; then
  usage
  exit 0
fi
if [ "$#" -ne 1 ] || [ "$1" != "--yes" ]; then
  usage >&2
  exit 2
fi

command -v kubectl >/dev/null 2>&1 || die "kubectl is not installed"
command -v kind >/dev/null 2>&1 || die "kind is not installed"

current_context="$(kubectl config current-context 2>/dev/null || true)"
if [ "$current_context" != "$EXPECTED_CONTEXT" ]; then
  die "refusing to delete: current kubectl context is '${current_context:-<none>}', expected '$EXPECTED_CONTEXT'"
fi

if ! kind get clusters 2>/dev/null | grep -Fxq "$CLUSTER_NAME"; then
  printf 'kind cluster %s does not exist; nothing to delete\n' "$CLUSTER_NAME"
  exit 0
fi

printf 'Deleting kind cluster %s (context verified: %s)\n' "$CLUSTER_NAME" "$EXPECTED_CONTEXT"
kind delete cluster --name "$CLUSTER_NAME"
printf 'Deleted kind cluster %s\n' "$CLUSTER_NAME"
