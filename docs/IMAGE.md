# InfraForge Image Contract: `forge-api`

**Status:** Draft — Step 2.1 complete (2026-12-24 local / 2026-12-23 UTC). Step 2.2 will record the promoted digest and update the raw Deployment; Step 2.4 will add the size and vulnerability baseline. Until then, `workloads/forge-api/deploy/raw/deployment.yaml` still references the Phase 1 local tag `forge-api:0.1.0`.

## Base images (digest-pinned)

| Stage | Image | Digest (OCI image index) | Role |
|-------|-------|--------------------------|------|
| Build | `golang:1.27.5` | `sha256:3e9fdd830830e9c6005d172aefd8a14aa1fd193c9975c6cb244b7810173f6d1a` | Compiles the static Linux binary |
| Runtime | `gcr.io/distroless/static-debian13:nonroot` | `sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5` | Shell-free, non-root runtime base |

The pins live in `scripts/versions.env` as `GO_BUILDER_IMAGE` and `RUNTIME_BASE_IMAGE` and are mirrored as `ARG` defaults in `workloads/forge-api/Dockerfile`. `scripts/verify-tools.sh --strict` and `scripts/build-image.sh` fail if a pin is not digest-qualified or if the Dockerfile defaults drift from `scripts/versions.env`. On 2026-12-23 UTC, `docker buildx imagetools inspect` resolved both tags to the exact index digests above; no floating tags (`latest`) are permitted (ADR-0014).

## Build stages

1. **`build` (`${GO_BUILDER_IMAGE}`):**
   - `WORKDIR /src`; `GOTOOLCHAIN=local`, `CGO_ENABLED=0`, `GOOS=linux`, `GOFLAGS=-mod=readonly`.
   - Copies `go.mod` and `go.sum` first and runs `go mod download && go mod verify` before copying the rest of the source.
   - Builds `./cmd/server` with deterministic flags:
     ```text
     go build -trimpath -buildvcs=false \
       -ldflags="-s -w -buildid= -X main.version=${VERSION} -X main.commit=${COMMIT} -X main.buildDate=${BUILD_DATE}" \
       -o /out/forge-api ./cmd/server
     ```
2. **Runtime (`${RUNTIME_BASE_IMAGE}`):**
   - Copies only `/out/forge-api` from the build stage to `/usr/local/bin/forge-api`.
   - Adds OCI labels (`title`, `description`, `version`, `revision`, `created`, `source`) and sets `USER 65532:65532`, `EXPOSE 8080`, `CMD ["/usr/local/bin/forge-api"]`.

## Runtime contract

- **User/group:** `65532:65532` (distroless `nonroot`), enforced in the image and matched by the raw Deployment security context.
- **No shell:** the runtime image has no `/bin/sh` or package manager. The Step 2.1 probe exits `127` with `runc` reporting `stat /bin/sh: no such file or directory`. Debug with Kubernetes ephemeral containers, not by adding a shell to the image.
- **Command:** `CMD ["/usr/local/bin/forge-api"]` (no `ENTRYPOINT`). The binary takes no CLI flags, so using `CMD` lets `docker run <image> /bin/sh ...` fail fast as a shell-absence probe and lets debug invocations replace the command directly.
- **Static binary:** `CGO_ENABLED=0`; the build-stage check reports `not a dynamic executable`.
- **State and ports:** stateless, listens on `8080` by default (`PORT`), `CHAOS_ENABLED=false` by default, and requires no writable filesystem paths. The raw Deployment already declares `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, all capabilities dropped, and `RuntimeDefault` seccomp; running the new image under those settings in-cluster is verified in Steps 2.2–2.3.
- **Build arguments and labels:** `scripts/build-image.sh` supplies `VERSION`, `COMMIT` (from `git rev-parse HEAD`), and UTC `BUILD_DATE` (RFC 3339). A bare `docker build` without these arguments defaults `COMMIT` and `BUILD_DATE` to `unknown` and `VERSION` to `0.1.0`.
- **Digest behavior:** Go build flags are deterministic, but BuildKit image metadata/attestations mean the image index digest changes on rebuild. Step 2.2 therefore builds once, captures the digest, and deploys that exact digest rather than rebuilding per environment.

## Build context

`workloads/forge-api/.dockerignore` excludes `.git`, `.gitignore`, `.dockerignore`, `Dockerfile`, `deploy/`, `dist/`, `coverage.out`, `*.out`, `*.test`, `.env`, and `.env.*` so only Go source inputs and module files enter the build context.

## Build and verify

```bash
cd "$(git rev-parse --show-toplevel)"
source scripts/versions.env

# Wrapper (Step 2.1 interface; Step 2.2 adds --output for digest capture)
bash scripts/build-image.sh --tag 0.2.0

# Step 2.1 direct verification
docker build --pull=false --build-arg VERSION=0.2.0 -t forge-api:0.2.0 workloads/forge-api
docker image inspect forge-api:0.2.0 --format '{{.Config.User}}' | grep -qx '65532:65532'
docker image inspect forge-api:0.2.0 --format '{{json .Config.Labels}}' | jq -e '."org.opencontainers.image.version" == "0.2.0"'
if docker run --rm forge-api:0.2.0 /bin/sh -c 'echo shell-present' >/dev/null 2>&1; then
  echo "ERROR: shell present in runtime image"; exit 1
fi
```

## Step 2.1 local artifact (not yet promoted)

- Local verification image: `forge-api:0.2.0`; `User=65532:65532`; `Cmd=["/usr/local/bin/forge-api"]`; labels include `org.opencontainers.image.version=0.2.0` and `org.opencontainers.image.title=forge-api`.
- Observed size: `23,282,585` bytes (~22.2 MiB). This is an informational Step 2.1 value; the formal size/layer and vulnerability baseline is recorded in Step 2.4.
- Shell-absence probe exits `127` (`/bin/sh` absent); static-link check reports `not a dynamic executable`; local container smoke and `scripts/smoke-workload.sh` passed.
- Evidence: [`docs/evidence/phase-2/2.1-hardened-image.txt`](evidence/phase-2/2.1-hardened-image.txt). The promoted digest is intentionally not recorded here yet; Step 2.2 will build once and capture it in `dist/image-digest.txt` and this document.
