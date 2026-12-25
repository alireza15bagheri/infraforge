#!/usr/bin/env bash
# Scan a local Docker image for HIGH/CRITICAL vulnerabilities using pinned Trivy.
#
# Refuses :latest or untagged image references, inspects the existing local
# image only (never triggers a remote pull), and exits non-zero on scan errors
# or HIGH/CRITICAL findings. Prints scan_image=passed only when Trivy exits 0.
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
VERSIONS_FILE="$REPO_ROOT/scripts/versions.env"

usage() {
  cat <<'EOF'
Usage: scripts/scan-image.sh <image-ref>

Scans an image that already exists in the local Docker daemon with the pinned
Trivy version from scripts/versions.env:

  trivy image --image-src docker --scanners vuln --severity HIGH,CRITICAL \
    --exit-code 1 --no-progress --disable-telemetry --skip-version-check <image-ref>

Refuses :latest, digest-invalid, and untagged references (implicit latest).
Exits 0 and prints scan_image=passed only when no HIGH/CRITICAL vulnerabilities
are found; any finding or scan error exits non-zero. No ignore files, severity
lowering, or remote pulls are allowed.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

if [ "$#" -gt 1 ]; then
  printf 'ERROR: expected exactly one image reference\n' >&2
  usage >&2
  exit 2
fi
case "${1:-}" in
  -h|--help)
    usage
    exit 0
    ;;
  '')
    usage >&2
    exit 2
    ;;
  -*)
    printf 'ERROR: unknown option: %s\n' "$1" >&2
    usage >&2
    exit 2
    ;;
esac

image="$1"
case "$image" in
  *:latest|*:latest@*)
    die "refusing :latest image reference: $image"
    ;;
  *@sha256:*)
    printf '%s' "$image" | grep -Eq '@sha256:[0-9a-f]{64}$' \
      || die "invalid digest reference (expected @sha256:<64 lowercase hex>): $image"
    ;;
  *)
    last_segment="${image##*/}"
    case "$last_segment" in
      *:*) ;;
      *) die "image '$image' has no explicit tag or @sha256 digest (implicit latest is not allowed)" ;;
    esac
    ;;
esac

for cmd in docker trivy; do
  command -v "$cmd" >/dev/null 2>&1 || die "required command not found: $cmd"
done
[ -r "$VERSIONS_FILE" ] || die "missing $VERSIONS_FILE"
# shellcheck disable=SC1090
. "$VERSIONS_FILE"

expected_version="${TRIVY_VERSION:-}"
[ -n "$expected_version" ] || die "TRIVY_VERSION is not set in scripts/versions.env"
installed_version="$(trivy --version 2>/dev/null | awk '/^Version:/ {print $2; exit}')" || true
installed_version="${installed_version#v}"
expected_normalized="${expected_version#v}"
[ -n "$installed_version" ] || die "could not determine installed trivy version"
[ "$installed_version" = "$expected_normalized" ] \
  || die "trivy $installed_version does not match pinned TRIVY_VERSION=$expected_version"
echo "OK: trivy $installed_version matches scripts/versions.env"

docker info >/dev/null 2>&1 || die "Docker daemon is not reachable"
image_id="$(docker image inspect "$image" --format '{{.Id}}' 2>/dev/null)" \
  || die "image '$image' is not present in the local Docker daemon; build or load it first"
printf '%s' "$image_id" | grep -Eq '^sha256:[0-9a-f]{64}$' \
  || die "unexpected local image ID for '$image': ${image_id:-<empty>}"
echo "scan_image_ref=$image"
echo "scan_image_id=$image_id"

set +e
trivy image \
  --image-src docker \
  --scanners vuln \
  --severity HIGH,CRITICAL \
  --exit-code 1 \
  --no-progress \
  --disable-telemetry \
  --skip-version-check \
  "$image"
trivy_rc=$?
set -e

if [ "$trivy_rc" -eq 0 ]; then
  echo "scan_image=passed image=$image severity=HIGH,CRITICAL"
else
  echo "scan_image=failed image=$image severity=HIGH,CRITICAL trivy_exit=$trivy_rc" >&2
  exit "$trivy_rc"
fi
