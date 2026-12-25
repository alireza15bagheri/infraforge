# Changelog

All notable changes to this project are documented here.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html)
once implementation releases begin. Planning milestones use `-planning` suffixes.

## [Unreleased]

### Added

- **2026-12-25 — Step 2.4 (image size and vulnerability baseline):** installed checksum-verified Trivy `v0.77.0` (`trivy_0.77.0_Linux-64bit.tar.gz` SHA-256 `c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6`), pinned `TRIVY_VERSION="v0.77.0"` in `scripts/versions.env`, added `trivy` to `scripts/verify-tools.sh --inventory`/`--strict` (with fail-closed version-mismatch test), and added `scripts/scan-image.sh` to reject `:latest`/untagged/invalid-digest refs, scan only the local Docker image with `--scanners vuln --severity HIGH,CRITICAL --exit-code 1` (no ignore rules or severity lowering), and propagate findings/errors as non-zero. Recorded the `forge-api:0.2.0` baseline: `23,282,679` bytes, `14` layers, digest unchanged from Step 2.2, Trivy DB version 2 (`UpdatedAt` 2026-12-24 19:11:03 UTC), and 0 HIGH/CRITICAL findings in Debian 13.8 (6 packages) and `/usr/local/bin/forge-api` (Go binary) with `scan_image=passed`. Verified argument validation, pin mismatch rejection, finding-gate propagation, missing-local-image no-pull, `bash -n`, and `git diff --check`. Evidence: `docs/evidence/phase-2/2.4-image-size.txt` and `docs/evidence/phase-2/2.4-trivy.txt`; baseline table in `docs/IMAGE.md`. Next step is 2.5.
- **2026-12-24 — Step 2.3 (in-cluster runtime security proof):** added `scripts/verify-runtime-security.sh` to assert the `kind-infraforge` context, deployment/Ready pod, Deployment and live Pod security contexts (`runAsNonRoot`, UID/GID `65532:65532`, `RuntimeDefault` seccomp, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, capabilities drop `ALL` with none added, non-privileged), digest-pinned image and running pod `imageID`, node containerd OCI runtime spec (UID/GID, `noNewPrivileges=true`, empty capabilities, read-only rootfs, seccomp `defaultAction=SCMP_ACT_ERRNO`), and failed `/bin/sh`, `/bin/bash`, and `/bin/ash` exec probes. Ran the plan's three security-context/digest commands, the shell-probe check, and the script (`verify_runtime_security=passed`); no manifest or image changes were needed. Evidence: `docs/evidence/phase-2/2.3-runtime-security.txt`. Next step is 2.4.
- **2026-12-24 — Step 2.2 (build once, capture digest, deploy by digest):** extended `scripts/build-image.sh` with fail-closed `--output <path>` digest capture (validates a `sha256` image ID and writes atomically) and ignored `dist/`. Built `forge-api:0.2.0` once from commit `744f8818be81223446e40f8ddda623f9d95d1588`, captured `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` in `dist/image-digest.txt`, and pinned `workloads/forge-api/deploy/raw/deployment.yaml` to `forge-api@sha256:74578...` with version labels `0.2.0`. Verified Docker `.Id` equals the digest, loaded into kind, applied, and confirmed rollout, live Deployment image, pod `imageID`, port-forward `/healthz`/`/readyz`/`/version` (`0.2.0`), `/`, `/metrics`, disabled `/chaos`, `scripts/smoke-workload.sh`, and `scripts/verify-phase-1.sh`. Diagnosed and resolved an initial local kind `ImagePullBackOff` (`pull access denied`) by registering the loaded image under its digest name in node containerd (no registry pull); documented in `docs/RUNBOOK.md` §5.1. Evidence: `docs/evidence/phase-2/2.2-digest.txt`; digest/promotion rule in `docs/IMAGE.md`. Next step is 2.3.
- **2026-12-24 — Step 2.1 (hardened digest-pinned distroless image):** replaced the basic Alpine build with a multi-stage, digest-pinned `golang:1.27.5` builder and `gcr.io/distroless/static-debian13:nonroot` runtime, static `CGO_ENABLED=0` binary with deterministic Go flags, `USER 65532:65532`, OCI labels, tightened `.dockerignore`, and `scripts/build-image.sh`; added `GO_BUILDER_IMAGE`/`RUNTIME_BASE_IMAGE` to `scripts/versions.env` and extended `scripts/verify-tools.sh --strict` to enforce the new digest pins and matching Dockerfile defaults. Verified remote tag-to-digest resolution, `bash -n`, Go unit tests/vet/mod verify, the plan's build/inspect checks (`User=65532:65532`, OCI version `0.2.0`), `/bin/sh` absence (probe exit 127), static linking, local container smoke, build-wrapper labels, and `git diff --check`; evidence at `docs/evidence/phase-2/2.1-hardened-image.txt` and draft contract at `docs/IMAGE.md`. Deployment remains on `forge-api:0.1.0` until Step 2.2. Next step is 2.2.
- **2026-12-23 — Step 1.7 (Phase 1 gate and baseline tag):** added `scripts/verify-phase-1.sh` to check context/API readiness, node readiness, `forge-dev` restricted PSS labels, `forge-api` rollout/pod readiness, absence of `:latest` in manifests, and the port-forward `/healthz`, `/readyz`, `/version`, `/` contract plus `scripts/smoke-workload.sh`. Verified `bash -n`, the gate run (`verify_phase_1=passed`), and `git diff --check`; evidence at `docs/evidence/phase-1/1.7-phase-1-verify.txt`. Phase 1 is complete and tagged `phase-1-baseline`. Next step is 2.1.
- **2026-12-22 — Step 1.6 (raw deployment and port-forward smoke):** loaded `forge-api:0.1.0` into the `infraforge` kind node, applied the raw `forge-dev` Deployment/Service, and verified a 1/1 rollout plus live restricted-PSS security-context assertions. Port-forward checks for `/healthz`, `/readyz`, `/version`, `/`, `/metrics`, and the disabled `/chaos` 404 passed via `scripts/smoke-workload.sh`. Evidence: `docs/evidence/phase-1/1.6-raw-deploy.txt`. Next step is 1.7.
- **2026-12-21 — Step 1.5 (minimal `forge-api` walking skeleton):** added the Go 1.27.5 reference service under `workloads/forge-api` with `GET /`, `/version`, `/healthz`, `/readyz`, `/metrics`, and disabled-by-default `POST /chaos`; unit tests, a basic PSS-compatible multi-stage Dockerfile, `.dockerignore`, raw `forge-dev` Deployment/Service manifests, and `scripts/smoke-workload.sh`. Verified `gofmt`, `go test ./...`, `go vet ./...`, `go mod verify`, Docker build/run, endpoint checks, the `/chaos` 404 default, enabled-mode fault behavior, and manifest validation. Evidence: `docs/evidence/phase-1/1.5-forge-api.txt`. Next step is 1.6.
- **2026-12-20 — Step 1.4 (cluster smoke test and `forge-dev` namespace seed):** pinned `BUSYBOX_IMAGE` (`busybox:1.38.0@sha256:850f8d5ddea5167d5818f023fbbf809d9dcffc9d3c844e597e26b27b401ab7d5`) in `scripts/versions.env` and extended `scripts/verify-tools.sh --strict` to require both `KIND_NODE_IMAGE` and `BUSYBOX_IMAGE` digest pins. Added `platform/namespaces/forge-dev.yaml` with restricted PSS `enforce`/`audit`/`warn` labels, validated it with `kubeconform`, applied it to `kind-infraforge`, and verified a digest-pinned DNS smoke pod resolved `kubernetes.default.svc.cluster.local` before deleting the pod; `storageclass standard` remains available. Evidence: `docs/evidence/phase-1/1.4-cluster-smoke.txt` (includes the initial CoreDNS-startup failure and successful retry). Next step is 1.5.
- **2026-12-19 — Step 1.3 (pinned single-node kind cluster):** added `platform/kind/kind-config.yaml` (digest-pinned node image, `ingress-ready=true`, localhost-only host ports 80/443 and API server), `scripts/cluster-create.sh` (validates pin/config/ports/duplicate cluster before creating), and `scripts/cluster-delete.sh` (requires `--yes` and current context `kind-infraforge`). Created and verified cluster `infraforge` with Kubernetes `v1.37.0`, a Ready control-plane node, `/readyz` `ok`, and default `standard` StorageClass; guarded delete/recreate lifecycle passed. Evidence: `docs/evidence/phase-1/1.3-kind-create.txt`. Step 1.4 followed.
- **2026-12-18 — Step 1.1 (host inventory and repository baseline):** added `scripts/verify-tools.sh` (`--inventory` and `--strict`), `docs/TOOLS.md` with the observed host baseline and blockers, and `docs/evidence/phase-1/1.1-host-inventory.txt`. The current host is not execution-ready for Step 1.2: it is Git Bash on Windows with no WSL2 or Docker, and virtualization for a Linux guest is unconfirmed.

### Changed

- **2026-12-19 — WSL2 memory gate cleared; Step 1.3 unblocked:** after increasing the WSL2 allocation, WSL2 and Docker report **4.80 GiB (4919 MiB)** RAM, meeting the 4 GiB constrained minimum in ADR-0002 (below the 6 GB working baseline). Refreshed `docs/evidence/phase-1/1.1-host-inventory.txt` (`Blocker: none detected by inventory`), re-confirmed `bash scripts/verify-tools.sh --strict` exits 0, and confirmed ports 80/443 are free. Step 1.3 was next and ran under the constrained profile.
- **2026-12-19 — Steps 1.1/1.2 re-verified in WSL2 Ubuntu 26.04; core toolchain pinned:** added `scripts/versions.env` with checksum-verified exact pins for git, Docker Engine, kubectl, kind, Helm, jq, yq, curl, Go, kubeconform, and the digest-pinned kind node image; `scripts/verify-tools.sh --strict` prints `verify_tools_strict=passed` and exits 0. Added WSL2 verification evidence (`docs/evidence/phase-1/1.2-toolchain.txt`) and refreshed the host inventory. **Remaining blocker at that time:** WSL2/Docker saw 3.71 GiB (3795 MiB) RAM, below the 4 GiB minimum; resolved by the entry above.
- **2026-12-19 — Step 1.2 blocked:** prerequisite check on the current Windows/Git Bash host confirmed Docker is unavailable and WSL2 is not installed. Recorded the blocker in `docs/EXECUTION_PLAN.md`, `docs/TOOLS.md`, and `docs/evidence/phase-1/1.2-blocked.txt`; no `scripts/versions.env`, tools, or cluster were created.
- Audited `docs/EXECUTION_PLAN.md` against the project handoff and roadmap: clarified Phase 8 fault-injection/canary rollback semantics, strengthened Step 1.3/3.1/3.6/7.1 checks and prerequisites, and specified strict verification, WSL2 notes, and demo media expectations.

### Fixed

- Nothing yet.

### Security

- Nothing yet.

## [0.1.0-planning] - 2026-12-18

### Added

- Planning baseline for the local-first, GitOps-operated Kubernetes platform (InfraForge).
- `README.md`: executive overview, architecture summary, constraints, non-goals, planned layout, placeholder quickstart, and documentation/evidence links.
- `ROADMAP.md`: 10-phase roadmap with scope, dependency order, timeboxes, exit criteria, resource gates, non-goals, stretch goals, and portfolio narrative.
- `docs/EXECUTION_PLAN.md`: granular step checklist with standalone verification commands, failure/rollback checks, and documentation targets.
- `docs/ARCHITECTURE.md`: layer diagram, stateful data boundaries, trust boundaries, resource budget, and failure domains.
- `docs/DECISIONS.md`: ADR index and initial accepted/provisional decisions, including the 6 GB baseline / 4 GB constrained profile.
- `docs/RUNBOOK.md` and `docs/POSTMORTEMS/TEMPLATE.md`: starter operational structure, health checks, recovery procedures, and blameless postmortem template with MTTR.
- `docs/evidence/README.md`: evidence policy and index scaffold.
- `AGENTS.md`: implementation guardrails (pinning, cross-platform commands, deterministic verification, workload preservation, safety).
- Locked planning inputs: Linux host (Debian/Ubuntu or RHEL family), 4–6 GB RAM, local `kind` only, $0/month, 5–8 hours/week over ~16 weeks, monorepo plus minimal status page.

### Changed

- N/A — initial planning baseline.

### Security

- No implementation artifacts, secrets, or credentials are included in this planning baseline.
