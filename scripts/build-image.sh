#!/usr/bin/env bash
# Build the hardened forge-api image with digest-pinned base images and OCI
# metadata. Builds once per invocation and, with --output, records the exact
# image digest that was built so manifests can reference that immutable image.
#
# Usage:
#   scripts/build-image.sh [--tag <version>] [--output <path>]
set -euo pipefail

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd -- "$SCRIPT_DIR/.." && pwd)"
VERSIONS_FILE="$REPO_ROOT/scripts/versions.env"
CONTEXT_DIR="$REPO_ROOT/workloads/forge-api"
DOCKERFILE="$CONTEXT_DIR/Dockerfile"

usage() {
  cat <<'EOF'
Usage: scripts/build-image.sh [--tag <version>] [--output <path>]

Builds the hardened forge-api image from workloads/forge-api using the
digest-pinned GO_BUILDER_IMAGE and RUNTIME_BASE_IMAGE from scripts/versions.env.
The build passes VERSION, COMMIT, and UTC BUILD_DATE build arguments so the
image carries matching OCI labels and /version metadata.

Options:
  --tag <version>   Image version/tag, for example 0.2.0 (default: 0.1.0).
                    A bare version builds forge-api:<version>.
  --output <path>   After the build, inspect the image digest (sha256:...)
                    and write it atomically to <path> (parent directories are
                    created). Relative paths are resolved from the current
                    directory. Do not rebuild between capturing the digest and
                    deploying it; rebuilds can change the digest.
  -h, --help        Show this help and exit.

The runtime image is distroless and shell-free; it runs as UID/GID 65532.
EOF
}

die() {
  printf 'ERROR: %s\n' "$*" >&2
  exit 1
}

is_digest_pinned() {
  local image="$1" digest
  case "$image" in
    *@sha256:*) ;;
    *) return 1 ;;
  esac
  digest="${image##*@sha256:}"
  printf '%s' "$digest" | grep -Eq '^[0-9a-f]{64}$'
}

TAG="0.1.0"
OUTPUT=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --tag)
      [ "$#" -ge 2 ] || { printf 'ERROR: --tag requires a value\n' >&2; usage >&2; exit 2; }
      TAG="$2"
      shift 2
      ;;
    --output)
      [ "$#" -ge 2 ] || { printf 'ERROR: --output requires a path\n' >&2; usage >&2; exit 2; }
      [ -n "$2" ] || { printf 'ERROR: --output requires a non-empty path\n' >&2; usage >&2; exit 2; }
      OUTPUT="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      printf 'ERROR: unknown argument: %s\n' "$1" >&2
      usage >&2
      exit 2
      ;;
  esac
done

[ -f "$VERSIONS_FILE" ] || die "missing scripts/versions.env: $VERSIONS_FILE"
[ -f "$DOCKERFILE" ] || die "missing Dockerfile: $DOCKERFILE"
[ -n "$TAG" ] || die "--tag must not be empty"

case "$TAG" in
  *@*|latest|*:latest)
    die "--tag must be a version such as 0.2.0, not a digest or latest tag"
    ;;
  *:*)
    IMAGE_REF="$TAG"
    VERSION="${TAG##*:}"
    ;;
  *)
    IMAGE_REF="forge-api:${TAG}"
    VERSION="$TAG"
    ;;
esac
[ -n "$VERSION" ] || die "--tag must include a version"
[ "$VERSION" != "latest" ] || die "latest tags are prohibited"

OUTPUT_DIR=""
if [ -n "$OUTPUT" ]; then
  [ ! -d "$OUTPUT" ] || die "--output points to a directory: $OUTPUT"
  OUTPUT_DIR="$(dirname -- "$OUTPUT")"
  if [ -e "$OUTPUT_DIR" ] && [ ! -d "$OUTPUT_DIR" ]; then
    die "--output parent is not a directory: $OUTPUT_DIR"
  fi
fi

# shellcheck disable=SC1090
. "$VERSIONS_FILE"
GO_BUILDER_IMAGE="${GO_BUILDER_IMAGE:-}"
RUNTIME_BASE_IMAGE="${RUNTIME_BASE_IMAGE:-}"

is_digest_pinned "$GO_BUILDER_IMAGE" \
  || die "GO_BUILDER_IMAGE must be digest-pinned in scripts/versions.env"
is_digest_pinned "$RUNTIME_BASE_IMAGE" \
  || die "RUNTIME_BASE_IMAGE must be digest-pinned in scripts/versions.env"

grep -Fqx "ARG GO_BUILDER_IMAGE=${GO_BUILDER_IMAGE}" "$DOCKERFILE" \
  || die "Dockerfile GO_BUILDER_IMAGE default does not match scripts/versions.env"
grep -Fqx "ARG RUNTIME_BASE_IMAGE=${RUNTIME_BASE_IMAGE}" "$DOCKERFILE" \
  || die "Dockerfile RUNTIME_BASE_IMAGE default does not match scripts/versions.env"

command -v docker >/dev/null 2>&1 || die "docker is not installed"
docker info >/dev/null 2>&1 || die "Docker daemon is not reachable"
command -v git >/dev/null 2>&1 || die "git is not installed"
COMMIT="$(git -C "$REPO_ROOT" rev-parse HEAD 2>/dev/null || printf 'unknown')"
BUILD_DATE="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

printf 'Building %s from %s\n' "$IMAGE_REF" "$CONTEXT_DIR"
printf 'GO_BUILDER_IMAGE=%s\n' "$GO_BUILDER_IMAGE"
printf 'RUNTIME_BASE_IMAGE=%s\n' "$RUNTIME_BASE_IMAGE"
printf 'VERSION=%s COMMIT=%s BUILD_DATE=%s\n' "$VERSION" "$COMMIT" "$BUILD_DATE"

DOCKER_BUILDKIT=1 docker build \
  --pull=false \
  --build-arg "GO_BUILDER_IMAGE=${GO_BUILDER_IMAGE}" \
  --build-arg "RUNTIME_BASE_IMAGE=${RUNTIME_BASE_IMAGE}" \
  --build-arg "VERSION=${VERSION}" \
  --build-arg "COMMIT=${COMMIT}" \
  --build-arg "BUILD_DATE=${BUILD_DATE}" \
  --tag "$IMAGE_REF" \
  "$CONTEXT_DIR"

printf 'Built %s\n' "$IMAGE_REF"

if [ -n "$OUTPUT" ]; then
  DIGEST="$(docker image inspect "$IMAGE_REF" --format '{{.Id}}')"
  case "$DIGEST" in
    sha256:*) ;;
    *) die "unexpected image digest for ${IMAGE_REF}: ${DIGEST:-<empty>}" ;;
  esac
  printf '%s' "${DIGEST#sha256:}" | grep -Eq '^[0-9a-f]{64}$' \
    || die "image digest for ${IMAGE_REF} is not a sha256 digest: $DIGEST"

  mkdir -p -- "$OUTPUT_DIR" || die "cannot create output directory: $OUTPUT_DIR"
  OUTPUT_TMP="$(mktemp "${OUTPUT_DIR}/.image-digest.XXXXXX")"
  trap 'rm -f -- "${OUTPUT_TMP:-}"' EXIT
  printf '%s\n' "$DIGEST" > "$OUTPUT_TMP"
  mv -f -- "$OUTPUT_TMP" "$OUTPUT"
  trap - EXIT
  printf 'Digest: %s\n' "$DIGEST"
  printf 'Wrote digest to %s\n' "$OUTPUT"
fi
