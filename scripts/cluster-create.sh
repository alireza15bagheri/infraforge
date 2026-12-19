#!/usr/bin/env bash
# Create the single-node InfraForge kind cluster from the checked-in config.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
CONFIG_FILE="$REPO_ROOT/platform/kind/kind-config.yaml"
VERSIONS_FILE="$REPO_ROOT/scripts/versions.env"
CLUSTER_NAME="infraforge"

usage() {
  cat <<'EOF'
Usage: scripts/cluster-create.sh

Creates the single-node kind cluster "infraforge" from
platform/kind/kind-config.yaml using the digest-pinned KIND_NODE_IMAGE in
scripts/versions.env. Fails without changing anything if the cluster already
exists, the config image differs from the pin, Docker is unavailable, or host
ports 80/443 are already in use.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

if [ "$#" -ne 0 ]; then
  usage >&2
  exit 2
fi

[ -f "$CONFIG_FILE" ] || die "kind config not found: $CONFIG_FILE"
[ -f "$VERSIONS_FILE" ] || die "versions file not found: $VERSIONS_FILE"
command -v kind >/dev/null 2>&1 || die "kind is not installed"
command -v docker >/dev/null 2>&1 || die "docker is not installed"

# shellcheck disable=SC1090
. "$VERSIONS_FILE"
KIND_NODE_IMAGE="${KIND_NODE_IMAGE:-}"
printf '%s' "$KIND_NODE_IMAGE" \
  | grep -Eq '^[^[:space:]]+@sha256:[0-9a-f]{64}$' \
  || die "KIND_NODE_IMAGE must be pinned by digest in scripts/versions.env"

config_image="$(
  awk '/^[[:space:]]*image:[[:space:]]*/ {
    sub(/^[[:space:]]*image:[[:space:]]*/, "")
    gsub(/"/, "")
    print
    exit
  }' "$CONFIG_FILE"
)"
[ -n "$config_image" ] || die "no node image found in $CONFIG_FILE"
[ "$config_image" = "$KIND_NODE_IMAGE" ] \
  || die "kind config image ($config_image) does not match scripts/versions.env KIND_NODE_IMAGE ($KIND_NODE_IMAGE)"

docker info >/dev/null 2>&1 || die "Docker daemon is not reachable"

if kind get clusters 2>/dev/null | grep -Fxq "$CLUSTER_NAME"; then
  die "kind cluster '$CLUSTER_NAME' already exists; run 'bash scripts/cluster-delete.sh --yes' before recreating"
fi

port_in_use() {
  local port="$1"
  if command -v ss >/dev/null 2>&1; then
    [ -n "$(ss -ltnH "( sport = :${port} )" 2>/dev/null || true)" ]
  elif command -v lsof >/dev/null 2>&1; then
    lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1
  else
    return 1
  fi
}

for port in 80 443; do
  if port_in_use "$port"; then
    die "host port $port is already in use; stop the conflicting service before creating the cluster"
  fi
done

printf 'Creating kind cluster %s with image %s\n' "$CLUSTER_NAME" "$KIND_NODE_IMAGE"
kind create cluster \
  --name "$CLUSTER_NAME" \
  --config "$CONFIG_FILE" \
  --wait 240s

printf 'Created kind cluster %s; kubectl context is kind-%s\n' "$CLUSTER_NAME" "$CLUSTER_NAME"
