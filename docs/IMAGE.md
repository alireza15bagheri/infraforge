# InfraForge Image Contract: `forge-api`

**Status:** Draft — Steps 2.1–2.4 complete (2026-12-25 local / 2026-12-23–24 UTC). `workloads/forge-api/deploy/raw/deployment.yaml` is pinned to the promoted digest `forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`; Step 2.3 proved the runtime security settings in-cluster, Step 2.4 recorded the size and HIGH/CRITICAL vulnerability baseline (0 findings), and Step 2.5 will encode the Phase 2 gate and baseline tag.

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
- **No shell:** the runtime image has no `/bin/sh` or package manager. The Step 2.1 local probe exited `127` with `runc` reporting `stat /bin/sh: no such file or directory`; Step 2.3 verified in-cluster that exec probes for `/bin/sh`, `/bin/bash`, and `/bin/ash` fail with executable-absent errors (`stat /bin/sh: no such file or directory` for `/bin/sh`, rc=1). Debug with Kubernetes ephemeral containers, not by adding a shell to the image.
- **Command:** `CMD ["/usr/local/bin/forge-api"]` (no `ENTRYPOINT`). The binary takes no CLI flags, so using `CMD` lets `docker run <image> /bin/sh ...` fail fast as a shell-absence probe and lets debug invocations replace the command directly.
- **Static binary:** `CGO_ENABLED=0`; the build-stage check reports `not a dynamic executable`.
- **State and ports:** stateless, listens on `8080` by default (`PORT`), `CHAOS_ENABLED=false` by default, and requires no writable filesystem paths. The raw Deployment declares `readOnlyRootFilesystem: true`, `allowPrivilegeEscalation: false`, all capabilities dropped, and `RuntimeDefault` seccomp; Step 2.2 verified the digest-pinned image runs in-cluster under those settings, and Step 2.3 verified live enforcement in the node OCI runtime spec plus shell absence with `scripts/verify-runtime-security.sh`.
- **Build arguments and labels:** `scripts/build-image.sh` supplies `VERSION`, `COMMIT` (from `git rev-parse HEAD`), and UTC `BUILD_DATE` (RFC 3339). A bare `docker build` without these arguments defaults `COMMIT` and `BUILD_DATE` to `unknown` and `VERSION` to `0.1.0`.
- **Digest behavior:** Go build flags are deterministic, but BuildKit image metadata/attestations mean the image index digest changes on rebuild. Step 2.2 therefore builds once, captures the digest, and deploys that exact digest rather than rebuilding per environment. The promoted local build is the image-index digest `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` (written to the Git-ignored `dist/image-digest.txt`). Rebuilding changes the digest; update the Deployment, evidence, and `kind` load (and re-run `scripts/scan-image.sh`) after any rebuild.

## Build context

`workloads/forge-api/.dockerignore` excludes `.git`, `.gitignore`, `.dockerignore`, `Dockerfile`, `deploy/`, `dist/`, `coverage.out`, `*.out`, `*.test`, `.env`, and `.env.*` so only Go source inputs and module files enter the build context.

## Build and verify

```bash
cd "$(git rev-parse --show-toplevel)"
source scripts/versions.env

# Step 2.2 wrapper: build once and capture the exact digest
bash scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt
export DIGEST="$(cat dist/image-digest.txt)"

# Step 2.1 direct verification
docker build --pull=false --build-arg VERSION=0.2.0 -t forge-api:0.2.0 workloads/forge-api
docker image inspect forge-api:0.2.0 --format '{{.Config.User}}' | grep -qx '65532:65532'
docker image inspect forge-api:0.2.0 --format '{{json .Config.Labels}}' | jq -e '."org.opencontainers.image.version" == "0.2.0"'
if docker run --rm forge-api:0.2.0 /bin/sh -c 'echo shell-present' >/dev/null 2>&1; then
  echo "ERROR: shell present in runtime image"; exit 1
fi
```

## Promoted digest and promotion rule (Step 2.2)

- **Built once from commit `744f8818be81223446e40f8ddda623f9d95d1588`:** build finished `2026-12-24T07:15:53Z`; `forge-api:0.2.0` image size `23,282,679` bytes, `User=65532:65532`, `Cmd=["/usr/local/bin/forge-api"]`, labels `version=0.2.0`, `revision=744f8818be81223446e40f8ddda623f9d95d1588`, `created=2026-12-24T07:15:53Z`.
- **Captured digest:** `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` — 72-byte, single-line `dist/image-digest.txt`; equals `docker image inspect forge-api:0.2.0 --format '{{.Id}}'`. BuildKit exported manifest `sha256:ef4c97c64df7faff8540ca540a8dc95b19b613daf708574a01158bb9634469f0`, config `sha256:7921215d8e74d8da681c530ccb901f9b72e06ecdc3f8ef9780a52aacffb347b4`, attestation manifest `sha256:b1794a59b19033f2a3e5c41a5f502e63ba506e4de9afd68ce40f5df1a5ec8916`, and manifest list `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`.
- **Deployment reference:** `forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` in `workloads/forge-api/deploy/raw/deployment.yaml` (metadata/template version label `0.2.0`). Verified live Deployment image equals the captured digest, and running pod `imageID` is `docker.io/library/forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`.
- **Build/pin/load/deploy flow:**
  ```bash
  bash scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt
  export DIGEST="$(cat dist/image-digest.txt)"
  test "$(docker image inspect forge-api:0.2.0 --format '{{.Id}}')" = "$DIGEST"
  yq -i '.spec.template.spec.containers[0].image = "forge-api@" + strenv(DIGEST)' workloads/forge-api/deploy/raw/deployment.yaml
  kind load docker-image forge-api:0.2.0 --name infraforge
  # Local kind/Docker 29 caveat: if kubelet cannot resolve the digest reference
  # (ImagePullBackOff / pull access denied), register the already-loaded image
  # under its digest name in node containerd without any registry pull:
  docker exec infraforge-control-plane ctr -n k8s.io images tag --force --skip-reference-check \
    'docker.io/library/forge-api:0.2.0' "docker.io/library/forge-api@${DIGEST}"
  kubectl --context kind-infraforge apply -f workloads/forge-api/deploy/raw/
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  ```
- **Promotion rule:** never commit or run a tag-referenced workload manifest (`forge-api:0.2.0` is only the local build/load name). Build once, capture the digest with `--output`, pin the manifest to `forge-api@$DIGEST` with `yq` using that exact build, load that same image, and verify both the live Deployment image and pod `imageID`. Never rebuild between digest capture and deployment; after any rebuild, repeat the flow and update the manifest, evidence, and node image. Roll back with Git (restore the previous manifest or `git revert`), never by committing a tag-based manifest.
- **Local kind quirk observed:** Docker `29.10.2` + kind `v0.33.0` `kind load docker-image` registered `docker.io/library/forge-api:0.2.0` and an `import-2026-12-24@sha256:0261...` name in node containerd, but not a `docker.io/library/forge-api@sha256:74578...` name. Kubelet's CRI pull then attempted Docker Hub for the digest reference (`ImagePullBackOff`, `pull access denied`). Registering the digest name locally with `ctr -n k8s.io images tag --force --skip-reference-check` resolved it with no registry pull; see RUNBOOK §5.1.
- **Evidence:** [`docs/evidence/phase-2/2.2-digest.txt`](evidence/phase-2/2.2-digest.txt).

## Runtime security verification (Step 2.3)

`bash scripts/verify-runtime-security.sh` proves the running workload's hardening in-cluster and prints `verify_runtime_security=passed`:

- **Deployment and live Pod:** `runAsNonRoot: true`, `runAsUser`/`runAsGroup` `65532:65532`, `seccompProfile.type: RuntimeDefault`, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, capabilities drop `["ALL"]` with no additions, and `privileged: false`.
- **Digest pin:** Deployment image is `forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`; the running pod's `imageID` is `docker.io/library/forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`.
- **OCI runtime spec (node containerd `crictl inspect`):** `CONTAINER_RUNNING`, process UID/GID `65532:65532`, `noNewPrivileges: true`, empty capabilities, root filesystem `readonly: true`, and seccomp `defaultAction: SCMP_ACT_ERRNO`.
- **No usable shell:** exec probes for `/bin/sh`, `/bin/bash`, and `/bin/ash` all fail with executable-absent errors (rc=1), as expected for the distroless runtime.
- **Evidence:** [`docs/evidence/phase-2/2.3-runtime-security.txt`](evidence/phase-2/2.3-runtime-security.txt).

## Size and vulnerability baseline (Step 2.4)

Measured on 2026-12-24 UTC (local 2026-12-25) against the promoted local `forge-api:0.2.0` image (`sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`) with Docker Engine 29.10.2 and pinned Trivy v0.77.0:

| Metric | Observed baseline |
|--------|-------------------|
| Image size | `23,282,679` bytes (~22.2 MiB) |
| Layers (`len .RootFS.Layers`) | `14` |
| Build base image | `golang:1.27.5@sha256:3e9fdd830830e9c6005d172aefd8a14aa1fd193c9975c6cb244b7810173f6d1a` |
| Runtime base image | `gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87e9823c5b48dcfb2c8604714ccb351ce59607327bcc4957448da279b5` |
| Platform / runtime | `linux/amd64`; Debian 13.8 metadata; workload binary `/usr/local/bin/forge-api` (Go binary); non-root `65532:65532` |
| Trivy vulnerability DB | version `2`; `UpdatedAt` `2026-12-24 19:11:03 UTC`; `DownloadedAt` `2026-12-24 22:07:00 UTC` |
| HIGH/CRITICAL scan | **0 findings**: `debian 13.8` (6 packages) `0`; `usr/local/bin/forge-api` (`gobinary`) `0` |
| Gate command / result | `bash scripts/scan-image.sh forge-api:0.2.0` → `scan_image=passed`, exit `0` |

- **Gate behavior:** `scripts/scan-image.sh <image-ref>` pins Trivy via `TRIVY_VERSION="v0.77.0"` from `scripts/versions.env`, refuses `:latest`, untagged (implicit latest), and invalid digest references, verifies the local Docker image exists before scanning (no remote pull), and runs `trivy image --image-src docker --scanners vuln --severity HIGH,CRITICAL --exit-code 1 --no-progress --disable-telemetry --skip-version-check`. Any HIGH/CRITICAL finding or scan error exits non-zero; no ignore files, `--ignore-unfixed`, or severity lowering are allowed.
- **Remediation:** on findings, update the pinned builder/runtime base digest or Go dependency, rebuild once, re-run the Step 2.2 digest pin/load/deploy flow and this baseline scan, and record new evidence. Never suppress findings to pass the gate. No cluster changes are required for the scan itself.
- **Evidence:** [`docs/evidence/phase-2/2.4-image-size.txt`](evidence/phase-2/2.4-image-size.txt) and [`docs/evidence/phase-2/2.4-trivy.txt`](evidence/phase-2/2.4-trivy.txt).

## Step 2.1 local build artifact (superseded for deployment by Step 2.2)

- Local verification image: `forge-api:0.2.0`; `User=65532:65532`; `Cmd=["/usr/local/bin/forge-api"]`; labels include `org.opencontainers.image.version=0.2.0` and `org.opencontainers.image.title=forge-api`.
- Observed size: `23,282,585` bytes (~22.2 MiB). This is an informational Step 2.1 value; the formal size/layer and vulnerability baseline is recorded in Step 2.4.
- Shell-absence probe exits `127` (`/bin/sh` absent); static-link check reports `not a dynamic executable`; local container smoke and `scripts/smoke-workload.sh` passed.
- Evidence: [`docs/evidence/phase-2/2.1-hardened-image.txt`](evidence/phase-2/2.1-hardened-image.txt). That build was superseded for deployment by the Step 2.2 digest build above; its image ID is not the promoted digest.
