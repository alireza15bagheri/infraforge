# Execution Plan

**Status:** Planning baseline (2026-12-18); implementation in progress. Completed steps carry a **Status:** line; phase gates stay unchecked until exit criteria pass.
**Purpose:** A dependency-honest checklist that a daily step prompt can execute one step at a time: `Execute step <STEP_ID> from docs/EXECUTION_PLAN.md`.

## How to execute a step

1. Work from the repository root in **bash** (native Linux or WSL2). Do not use PowerShell/cmd syntax.
2. Read [`AGENTS.md`](../AGENTS.md) and the target step completely.
3. Confirm prerequisites. If a prerequisite is missing, stop and report it; do not fake the result or jump ahead.
4. Create/update the step's primary artifacts.
5. Run the exact verification commands in a non-interactive bash shell with `set -euo pipefail` enabled (prepend it when running a block as a script; every committed script must start with it). Capture output under `docs/evidence/phase-N/<STEP_ID>-<slug>.txt` with commit SHA, date/time, environment, command, and result. Short evidence filenames in step artifact lists are relative to `docs/evidence/phase-N/`.
6. If verification fails, use the failure/rollback check, fix, and re-run. Do not weaken assertions to pass.
7. Update the listed docs and tick the step/phase gate only when verification passes.

## Global conventions

```bash
# Run at the start of every step
cd "$(git rev-parse --show-toplevel)"
export REPO_ROOT="$(pwd)"
export CLUSTER_NAME="infraforge"
export KUBECTL_CONTEXT="kind-infraforge"
kubectl config current-context   # destructive steps: must print kind-infraforge
```

| Item | Value |
|------|-------|
| Cluster / context | `infraforge` / `kind-infraforge` |
| Workload namespaces | `forge-dev`, `forge-staging`, `forge-prod` |
| Platform namespaces | `argocd`, `observability`, `sealed-secrets`, `argo-rollouts`, `ingress-nginx` |
| Phase 9 demo namespace | `data-demo` |
| Workload | `forge-api` (`workloads/forge-api`, chart `charts/forge-api`) |
| Image registry | `ghcr.io/<owner>/forge-api` (owner/repo recorded in Step 5.1) |
| Pinned versions | `scripts/versions.env` + `docs/TOOLS.md` (created in Step 1.1/1.2); never `latest` |
| Evidence | `docs/evidence/phase-N/<STEP_ID>-<slug>.txt` |
| Local host | Linux (Debian/Ubuntu or RHEL family) or WSL2; 6 GB working baseline, 4 GB constrained profile |

**Standalone rule:** each step repeats its prerequisites and uses `--context kind-infraforge` (no implicit current context). Steps may assume earlier steps are complete and verified. Steps marked **Stretch** are optional and never block core exit criteria.

## Phase gates

| Phase | Gate | Depends on | Timebox | Verification script (created in final step) |
|-------|------|------------|---------|---------------------------------------------|
| 1 | [x] Environment baseline + raw workload smoke test | — | Weeks 1–2 | `scripts/verify-phase-1.sh` |
| 2 | [ ] Hardened digest-pinned image | 1 | Week 3 | `scripts/verify-phase-2.sh` |
| 3 | [ ] Kubernetes packaging with Helm + resilience | 1–2 | Weeks 4–5 | `scripts/verify-phase-3.sh` |
| 4 | [ ] GitOps reconciliation, drift, rollback, sealed secret | 3 | Weeks 6–7 | `scripts/verify-phase-4.sh` |
| 5 | [ ] CI, scan, SBOM, signing, digest promotion | 4 | Weeks 8–9 | `scripts/verify-phase-5.sh` |
| 6 | [ ] OpenTofu provision + destroy/recreate | 4 | Week 10 | `scripts/verify-phase-6.sh` |
| 7 | [ ] Observability, SLI/SLO, alert + runbook | 5–6 | Weeks 11–12 | `scripts/verify-phase-7.sh` |
| 8 | [ ] Canary promotion + automatic rollback | 7 | Week 13 | `scripts/verify-phase-8.sh` |
| 9 | [ ] Backup/restore, chaos/load, postmortem + MTTR | 7–8 | Weeks 14–15 | `scripts/verify-phase-9.sh` |
| 10 | [ ] Clean-room bring-up + portfolio package | 1–9 | Week 16 | `scripts/verify-phase-10.sh` |

---

## Phase 1 — Orientation and environment baseline

**Goal:** one reproducible local environment and a clear mental model of the platform.
**Exit criteria:** `kubectl --context kind-infraforge get nodes` shows Ready; `forge-api` becomes Ready and passes smoke tests through port-forward; setup is documented and repeatable.
**Out of scope:** Argo CD, observability, ingress, CI, Helm, IaC, canaries, chaos.

### 1.1 Host inventory and repository baseline

- **Status:** Complete (2026-12-18 UTC; re-verified in WSL2 Ubuntu 26.04 on 2026-12-19 UTC). `scripts/verify-tools.sh --inventory` captured the WSL2 baseline in `docs/evidence/phase-1/1.1-host-inventory.txt`; `bash -n`, the inventory grep, and `git diff --check` passed inside WSL2. The host memory gate was re-checked after increasing the WSL2 allocation: WSL2 and Docker now see 4.80 GiB (4919 MiB), `Blocker: none detected by inventory`, above the 4 GiB constrained minimum and below the 6 GB working baseline; see `docs/TOOLS.md`. Step 1.3 may proceed under the constrained profile.
- **Goal:** Record the host OS, architecture, RAM, disk, and container runtime; create the inventory helper and evidence folder; confirm the repo starts clean.
- **Prerequisites:** Git clone of this repo; bash; no cluster or extra tools required.
- **Primary artifacts:** `scripts/verify-tools.sh` (supports `--inventory` and `--strict`), `docs/TOOLS.md` (created with host baseline section), `docs/evidence/phase-1/`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-tools.sh
  bash scripts/verify-tools.sh --inventory | tee docs/evidence/phase-1/1.1-host-inventory.txt
  grep -Eq 'OS:|RAM:|Disk:' docs/evidence/phase-1/1.1-host-inventory.txt
  git diff --check
  ```
- **Failure/rollback:** If RAM is below 4 GB, no hardware virtualization, or Docker is unavailable on this host, stop and record the blocker in `docs/TOOLS.md`/evidence; do not create a cluster. Rollback is limited to deleting the generated inventory file. Never remove pre-existing user tools.
- **Doc updates:** `docs/TOOLS.md` (host baseline incl. native Linux vs WSL2 and RAM visible to Docker), `README.md` (link/status if needed), `docs/DECISIONS.md` (confirm or supersede ADR-0002 if actual host differs).

### 1.2 Install and pin the core toolchain

- **Status:** Complete (2026-12-19 UTC; verification passed in WSL2 Ubuntu 26.04). Installed and checksum-verified `git 2.53.0`, Docker Engine `29.10.2`, `kubectl v1.37.0`, `kind v0.33.0`, Helm `v4.3.3`, `jq 1.8.2`, `yq v4.55.1`, `curl 8.18.0`, Go `1.27.5`, and `kubeconform v0.8.0`; pinned them plus the digest-pinned kind node image in `scripts/versions.env`. `source scripts/versions.env && bash scripts/verify-tools.sh --strict` printed `verify_tools_strict=passed` and exited 0; evidence in `docs/evidence/phase-1/1.2-toolchain.txt`. The earlier host memory blocker is cleared (WSL2/Docker now report 4.80 GiB / 4919 MiB, meeting the 4 GiB constrained minimum); `--strict` still passes after the memory change, and Step 1.3 subsequently completed under the constrained profile.
- **Goal:** Install and lock the core versions: `git`, Docker Engine, `kubectl`, `kind`, `helm`, `jq`, `yq`, `curl`, Go, and `kubeconform`.
- **Prerequisites:** Step 1.1 complete; Docker daemon running; `sudo`/package-manager access if tools are missing; internet access for downloads.
- **Primary artifacts:** `scripts/versions.env` (exact pinned versions + kind node image), `scripts/verify-tools.sh` (`--strict` fails on missing/mismatched versions), updated `docs/TOOLS.md`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash scripts/verify-tools.sh --strict
  docker info >/dev/null
  kubectl version --client -o yaml | grep -q 'gitVersion'
  kind version
  helm version --short
  go version
  kubeconform -v
  ```
- **Failure/rollback:** If a pinned version is unavailable for the host arch/distro, stop and record the exact error; choose a verified available version, update `scripts/versions.env` and `docs/TOOLS.md`, and add an ADR note if it changes the baseline. Do not proceed to 1.3 until `--strict` exits 0. Uninstall only tools newly added; never remove Docker or pre-existing user tools.
- **Doc updates:** `docs/TOOLS.md` (versions + Debian/RHEL/WSL2 install notes), `docs/DECISIONS.md` (ADR-0014 pinning), `CHANGELOG.md`.

### 1.3 Create the pinned single-node kind cluster

- **Status:** Complete (2026-12-19 UTC; verified in WSL2 Ubuntu 26.04). Added `platform/kind/kind-config.yaml` (single control-plane node, `ingress-ready=true`, localhost port mappings 80/443, digest-pinned node image), `scripts/cluster-create.sh`, and guarded `scripts/cluster-delete.sh`; cluster `infraforge` is running with context `kind-infraforge`. All Step 1.3 verification commands passed (`bash -n`, config greps, cluster/node readiness, `/readyz` = `ok`, `storageclass standard`), and a guarded delete/recreate lifecycle was verified; evidence in `docs/evidence/phase-1/1.3-kind-create.txt`. Cluster left running; Step 1.4 subsequently completed on it.
- **Goal:** Create cluster `infraforge` from a checked-in kind config using the pinned node image, with localhost port mappings 80/443 ready for later ingress.
- **Prerequisites:** Step 1.2 verified; Docker running; free RAM for one control-plane node; ports 80 and 443 free on the host.
- **Primary artifacts:** `platform/kind/kind-config.yaml` (single control-plane node labeled `ingress-ready=true`, `extraPortMappings` for host ports 80→container 80 and 443→container 443), `scripts/cluster-create.sh`, `scripts/cluster-delete.sh` (requires `--yes` and verifies `kind-infraforge` context before deleting), evidence `1.3-kind-create.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/cluster-create.sh scripts/cluster-delete.sh
  bash scripts/cluster-create.sh 2>&1 | tee docs/evidence/phase-1/1.3-kind-create.txt
  kind get clusters | grep -qx infraforge
  kubectl --context kind-infraforge get node -l ingress-ready=true -o name | grep -q .
  grep -Eq 'ingress-ready[^[:alnum:]]+true' platform/kind/kind-config.yaml
  grep -Eq 'hostPort:[[:space:]]*80([[:space:]]|$)' platform/kind/kind-config.yaml
  grep -Eq 'containerPort:[[:space:]]*80([[:space:]]|$)' platform/kind/kind-config.yaml
  grep -Eq 'hostPort:[[:space:]]*443([[:space:]]|$)' platform/kind/kind-config.yaml
  grep -Eq 'containerPort:[[:space:]]*443([[:space:]]|$)' platform/kind/kind-config.yaml
  kubectl --context kind-infraforge get nodes -o wide
  kubectl --context kind-infraforge get --raw='/readyz' | grep -qx ok
  kubectl --context kind-infraforge get storageclass standard >/dev/null
  ```
- **Failure/rollback:** Rollback: `bash scripts/cluster-delete.sh --yes` (deletes only `kind-infraforge`). If port 80/443 is busy, stop the conflicting local service or document a temporary mapping change; if the node goes NotReady/OOM, capture `docker info`, `free -h`, and kind logs, then apply the ADR-0002 constrained profile before retrying. No workloads exist yet.
- **Doc updates:** `docs/TOOLS.md` (kind node image + actual RAM), `docs/RUNBOOK.md` §5.7 (cluster create/delete names), `README.md` (quickstart status), `docs/DECISIONS.md` ADR-0001/0002.

### 1.4 Cluster smoke test and `forge-dev` namespace seed

- **Status:** Complete (2026-12-20 local / 2026-12-19 UTC; verified in WSL2 Ubuntu 26.04). Pinned `BUSYBOX_IMAGE` by digest in `scripts/versions.env`; `scripts/verify-tools.sh --strict` requires both image pins and passed. Added `platform/namespaces/forge-dev.yaml` with restricted PSS `enforce`/`audit`/`warn` labels and validated it with `kubeconform -strict`. Applied `forge-dev` and verified labels; the digest-pinned DNS smoke pod resolved `kubernetes.default.svc.cluster.local` and reached `Succeeded`, then was deleted; `storageclass standard` exists. An initial smoke attempt failed while CoreDNS was still starting after a WSL/Docker restart; after waiting for `/readyz` `ok` and CoreDNS Ready, the retry passed. Evidence: `docs/evidence/phase-1/1.4-cluster-smoke.txt`. **Next step is 1.5.**
- **Goal:** Prove pod scheduling, DNS/service networking, and storage class availability; create `forge-dev` with restricted Pod Security labels as the first environment namespace.
- **Prerequisites:** Step 1.3 verified; `BUSYBOX_IMAGE` pinned by digest in `scripts/versions.env`.
- **Primary artifacts:** `platform/namespaces/forge-dev.yaml` (PSS labels), evidence `1.4-cluster-smoke.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubectl --context kind-infraforge apply -f platform/namespaces/forge-dev.yaml
  kubectl --context kind-infraforge get ns forge-dev --show-labels | grep -q 'pod-security.kubernetes.io/enforce=restricted'
  kubectl --context kind-infraforge run dns-test --image="${BUSYBOX_IMAGE}" --restart=Never --command -- nslookup kubernetes.default.svc.cluster.local
  kubectl --context kind-infraforge wait --for=jsonpath='{.status.phase}'=Succeeded pod/dns-test --timeout=90s
  kubectl --context kind-infraforge logs dns-test | tee docs/evidence/phase-1/1.4-cluster-smoke.txt
  kubectl --context kind-infraforge delete pod dns-test --wait=true
  kubectl --context kind-infraforge get storageclass standard >/dev/null
  ```
- **Failure/rollback:** Delete `pod/dns-test` if it remains; if DNS fails, inspect `kubectl --context kind-infraforge -n kube-system get pods` and CoreDNS logs, then recreate the cluster only if networking is broken. If `forge-dev` labels are wrong, re-apply the manifest; no workload depends on it yet.
- **Doc updates:** `docs/RUNBOOK.md` §2 (health checks), `docs/DECISIONS.md` ADR-0006 (namespace model).

### 1.5 Minimal `forge-api` walking skeleton

- **Status:** Complete (2026-12-21; verified in WSL2 Ubuntu 26.04). Added `workloads/forge-api` (Go 1.27.5, standard-library HTTP, `github.com/prometheus/client_golang` v1.25.0), unit tests, a basic PSS-compatible multi-stage Dockerfile, `.dockerignore`, raw `forge-dev` Deployment/Service manifests, and `scripts/smoke-workload.sh`. Ran `gofmt -l .`, `go test ./...`, `go vet ./...`, `go mod verify`, `docker build -t forge-api:0.1.0 .`, the Docker endpoint and `/chaos` checks, `scripts/smoke-workload.sh`, `kubeconform -strict`, and manifest PSS assertions; all passed. The default `POST /chaos` returns 404, and the enabled-mode check confirms error injection affects only `GET /`. Evidence: `docs/evidence/phase-1/1.5-forge-api.txt`. **Next step is 1.6.**
- **Goal:** Build the minimal Go reference service with `/` status page, `/version`, `/healthz`, `/readyz`, `/metrics`, and disabled-by-default `POST /chaos`; add tests, a basic PSS-compatible Dockerfile, and raw manifests.
- **Prerequisites:** Step 1.2 (Go, Docker) verified; `forge-dev` namespace exists from 1.4.
- **Primary artifacts:** `workloads/forge-api/go.mod`, `go.sum`, `cmd/server/main.go`, `internal/` handlers/metrics, `web/index.html`, `workloads/forge-api/Dockerfile` (basic), `.dockerignore`, `workloads/forge-api/deploy/raw/{deployment,service}.yaml`, `scripts/smoke-workload.sh`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)/workloads/forge-api"
  go test ./...
  go vet ./...
  docker build -t forge-api:0.1.0 .
  trap 'docker rm -f forge-api-smoke >/dev/null 2>&1' EXIT
  docker run --rm -d --name forge-api-smoke -p 18080:8080 forge-api:0.1.0
  for i in $(seq 1 20); do curl -fsS http://localhost:18080/healthz >/dev/null 2>&1 && break; sleep 1; done
  curl -fsS http://localhost:18080/readyz
  curl -fsS http://localhost:18080/version | jq -e '.version'
  curl -fsS http://localhost:18080/ | grep -q 'InfraForge'
  curl -fsS http://localhost:18080/metrics | grep -q 'forge_api_http_requests_total'
  test "$(curl -sS -o /dev/null -w '%{http_code}' -X POST http://localhost:18080/chaos)" = "404"
  docker rm -f forge-api-smoke
  ```
- **Failure/rollback:** Remove the smoke container/image if present; fix tests/code and rerun. Do not proceed to 1.6 with failing tests or a disabled `/chaos` returning non-404. No cluster changes.
- **Doc updates:** `README.md` (workload contract), `docs/ARCHITECTURE.md` (component), `docs/DECISIONS.md` ADR-0005 (confirm Go version), `CHANGELOG.md`.

### 1.6 Deploy raw manifests and verify through port-forward

- **Status:** Complete (2026-12-22; verified in WSL2 Ubuntu 26.04). Loaded `forge-api:0.1.0` into kind, applied the raw manifests to `forge-dev`, and confirmed the restricted namespace accepted the pod. `rollout status` reached 1/1 Available; live pod assertions confirmed non-root 65532:65532, `RuntimeDefault` seccomp, no privilege escalation, all capabilities dropped, read-only rootfs, and no service-account token mount. Port-forward checks for `/healthz`, `/readyz`, `/version`, `/`, `/metrics`, and `scripts/smoke-workload.sh` passed; default `POST /chaos` returned 404. Evidence: `docs/evidence/phase-1/1.6-raw-deploy.txt`. The deployment remains running for Step 1.7. **Next step is 1.7.**
- **Goal:** Load the image into kind, apply the raw Deployment/Service in `forge-dev` (PSS-compliant), wait for readiness, and pass the smoke test.
- **Prerequisites:** Steps 1.4 and 1.5 verified; raw manifests set `runAsNonRoot`, UID 65532, no privilege escalation, all capabilities dropped, read-only rootfs, `RuntimeDefault` seccomp, probes, and resource requests/limits.
- **Primary artifacts:** `workloads/forge-api/deploy/raw/deployment.yaml`, `service.yaml`, `scripts/smoke-workload.sh`, evidence `1.6-raw-deploy.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  kind load docker-image forge-api:0.1.0 --name infraforge
  kubectl --context kind-infraforge apply -f workloads/forge-api/deploy/raw/
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=120s
  kubectl --context kind-infraforge -n forge-dev port-forward svc/forge-api 18080:80 >/tmp/forge-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 2
  curl -fsS http://localhost:18080/healthz
  curl -fsS http://localhost:18080/readyz
  curl -fsS http://localhost:18080/ | grep -q 'InfraForge'
  curl -fsS http://localhost:18080/version | jq -e '.version'
  bash scripts/smoke-workload.sh --url http://localhost:18080
  kill "$PF_PID"
  ```
- **Failure/rollback:** Rollback: `kubectl --context kind-infraforge delete -f workloads/forge-api/deploy/raw/`; inspect `describe pod`, events, and logs. If PSS rejects the pod, fix the manifest security context; do not relax namespace labels. If image load fails, re-check `docker images` and `kind load`.
- **Doc updates:** `docs/RUNBOOK.md` §2 (port-forward smoke), `README.md` (quickstart status), `docs/evidence/README.md` (phase 1 entry), `docs/DECISIONS.md` (PSS note if added).

### 1.7 Phase 1 gate, verification script, and baseline tag

- **Status:** Complete (2026-12-23 local / 2026-12-22 UTC; verified in WSL2 Ubuntu 26.04). Added `scripts/verify-phase-1.sh` and verified `bash -n`, the gate run (`verify_phase_1=passed`), and `git diff --check`. The script checks context/API readiness, node readiness, `forge-dev` restricted PSS labels, `forge-api` rollout/pod readiness, absence of `:latest` in manifests, and the port-forward endpoint contract including `scripts/smoke-workload.sh`; evidence in `docs/evidence/phase-1/1.7-phase-1-verify.txt`. Phase 1 gate passed and annotated tag `phase-1-baseline` was created at the final commit. **Next step is 2.1.**
- **Goal:** Encode Phase 1 checks in a repeatable script, confirm exit criteria, capture evidence, and tag `phase-1-baseline`.
- **Prerequisites:** Steps 1.1–1.6 verified; all artifacts committed (except the tag).
- **Primary artifacts:** `scripts/verify-phase-1.sh` (checks cluster, `forge-dev` PSS label, deployment readiness, port-forward `/healthz`, `/readyz`, `/version`, `/` status page, and no `:latest` in manifests), updated phase checklist, annotated tag `phase-1-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-1.sh
  bash scripts/verify-phase-1.sh 2>&1 | tee docs/evidence/phase-1/1.7-phase-1-verify.txt
  git diff --check
  if ! git rev-parse -q --verify "refs/tags/phase-1-baseline" >/dev/null; then
    git tag -a phase-1-baseline -m "Phase 1 baseline"
  fi
  test "$(git rev-list -n 1 phase-1-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix all failed checks before tagging. If the tag points at the wrong commit, delete only the local tag (`git tag -d phase-1-baseline`) and recreate after fixes. No cluster destruction required; use step-level rollbacks if a resource is broken.
- **Doc updates:** `README.md` (Phase 1 status/quickstart verified parts), `ROADMAP.md` (Phase 1 done), `CHANGELOG.md`, `docs/evidence/README.md` (phase 1 index), `docs/TOOLS.md` (final actual versions).

## Phase 2 — Container and image discipline

**Goal:** treat the container image as an immutable, inspectable, reproducible artifact.
**Exit criteria:** the same image digest runs locally and in the cluster; runtime security settings are enforced; no manifest uses `latest`; size and vulnerability baseline are documented.
**Out of scope:** CI signing/publishing (Phase 5), Helm chart (Phase 3).

### 2.1 Harden the Dockerfile and build context

- **Status:** Complete (2026-12-24 local / 2026-12-23 UTC; verified in WSL2 Ubuntu 26.04). Replaced the Alpine runtime with digest-pinned `golang:1.27.5` and `gcr.io/distroless/static-debian13:nonroot` base images, static `CGO_ENABLED=0` binary with deterministic build flags, UID/GID `65532:65532`, OCI labels, tightened `.dockerignore`, and `scripts/build-image.sh`; extended `scripts/verify-tools.sh --strict` for the new digest pins and Dockerfile defaults. Verified remote tag-to-digest resolution, `bash -n`, Go unit/vet/mod checks, the build/inspect/shell-absence checks below, static-link check (`not a dynamic executable`), local container smoke, `scripts/build-image.sh`, and `git diff --check`. Evidence: `docs/evidence/phase-2/2.1-hardened-image.txt`. **Next step is 2.2.** No cluster or Deployment changes were made.
- **Goal:** Replace the basic build with a multi-stage, digest-pinned, distroless image: static Go binary, non-root UID 65532, no shell, OCI labels, deterministic build flags, clean `.dockerignore`.
- **Prerequisites:** Phase 1 gate passed; Go and Docker working; `DOCKER_BUILDKIT=1` available.
- **Primary artifacts:** `workloads/forge-api/Dockerfile`, `workloads/forge-api/.dockerignore`, `scripts/build-image.sh`, updated `scripts/versions.env` (`GO_BUILDER_IMAGE`, `RUNTIME_BASE_IMAGE` pinned by digest), `docs/IMAGE.md` (draft).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/build-image.sh
  docker build --pull=false --build-arg VERSION=0.2.0 -t forge-api:0.2.0 workloads/forge-api
  docker image inspect forge-api:0.2.0 --format '{{.Config.User}}' | grep -qx '65532:65532'
  docker image inspect forge-api:0.2.0 --format '{{json .Config.Labels}}' | jq -e '."org.opencontainers.image.version" == "0.2.0"'
  if docker run --rm forge-api:0.2.0 /bin/sh -c 'echo shell-present' >/dev/null 2>&1; then
    echo "ERROR: shell present in runtime image"; exit 1
  fi
  ```
- **Failure/rollback:** Revert the Dockerfile/.dockerignore to the Phase 1 version and fix the build. Do not add a shell/package manager to the runtime image for debugging; use `kubectl --context kind-infraforge debug` ephemeral containers later. No cluster changes.
- **Doc updates:** `docs/IMAGE.md` (base images, build stages, runtime user), `docs/TOOLS.md` (image digests), `docs/DECISIONS.md` ADR-0014.

### 2.2 Build once, capture digest, deploy by digest

- **Status:** Complete (2026-12-24 local / 2026-12-24 UTC; verified in WSL2 Ubuntu 26.04). Extended `scripts/build-image.sh` with fail-closed `--output` digest capture (atomic write, `sha256` validation) and ignored `dist/`; built `forge-api:0.2.0` once and captured `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` in `dist/image-digest.txt` (72 bytes), matching Docker `.Id`. Updated `workloads/forge-api/deploy/raw/deployment.yaml` to `forge-api@sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` (version labels `0.2.0`), loaded into kind, applied, and verified rollout, live Deployment image, pod `imageID` digest suffix, port-forward `/healthz`/`/readyz`/`/version` (`0.2.0`), `/`, `/metrics`, disabled `POST /chaos`, `scripts/smoke-workload.sh`, and `scripts/verify-phase-1.sh`. An initial rollout hit `ImagePullBackOff` (`pull access denied`) because kind load registered only tag/import containerd names; resolved locally by registering the loaded tag under its digest name in node containerd (no registry pull; `RUNBOOK.md` §5.1). Evidence: `docs/evidence/phase-2/2.2-digest.txt`. **Next step is 2.3.** Deployment stays running for Step 2.3.
- **Goal:** Produce one image build, capture its immutable digest, and update the raw Deployment to reference the digest (not a tag).
- **Prerequisites:** Step 2.1 verified; `yq` installed; cluster running.
- **Primary artifacts:** `scripts/build-image.sh` (writes digest to `dist/image-digest.txt`), digest-pinned `workloads/forge-api/deploy/raw/deployment.yaml`, `docs/IMAGE.md` (digest + build command), evidence `2.2-digest.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt
  export DIGEST="$(cat dist/image-digest.txt)"
  test "$(docker image inspect forge-api:0.2.0 --format '{{.Id}}')" = "$DIGEST"
  yq -i '.spec.template.spec.containers[0].image = "forge-api@" + strenv(DIGEST)' workloads/forge-api/deploy/raw/deployment.yaml
  kind load docker-image forge-api:0.2.0 --name infraforge
  kubectl --context kind-infraforge apply -f workloads/forge-api/deploy/raw/
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}')" = "forge-api@${DIGEST}"
  kubectl --context kind-infraforge -n forge-dev get pod -l app.kubernetes.io/name=forge-api -o jsonpath='{.items[0].status.containerStatuses[0].imageID}' | grep -q "${DIGEST#sha256:}"
  ```
- **Failure/rollback:** If the digest reference does not resolve in kind, inspect `kubectl --context kind-infraforge -n forge-dev describe pod` and confirm the loaded image name matches `docker.io/library/forge-api`. Roll back by restoring the previous Deployment from Git (`git checkout -- workloads/forge-api/deploy/raw/deployment.yaml`); do not commit a tag-based manifest. Re-run `kind load` after any rebuild. **Local Docker 29.10.2 + kind v0.33.0 caveat (2026-12-24):** `kind load` registered only the tag/import names, so kubelet could not resolve the local digest reference; register it locally with `DIGEST="$(cat dist/image-digest.txt)" && docker exec infraforge-control-plane ctr -n k8s.io images tag --force --skip-reference-check 'docker.io/library/forge-api:0.2.0' "docker.io/library/forge-api@${DIGEST}"` (no registry pull; see `RUNBOOK.md` §5.1), then verify rollout and `imageID`.
- **Doc updates:** `docs/IMAGE.md` (digest, promotion rule), `docs/RUNBOOK.md` §5.1 (image pull issues), `CHANGELOG.md`.

### 2.3 Prove runtime security settings in-cluster

- **Status:** Complete (2026-12-24 local / 2026-12-24 UTC; verified in WSL2 Ubuntu 26.04). Added `scripts/verify-runtime-security.sh` and ran the plan's Deployment security-context, digest-pin, and shell-probe commands plus the script (`verify_runtime_security=passed`). Verified live Deployment/Pod security contexts (`runAsNonRoot`, UID/GID `65532:65532`, `RuntimeDefault` seccomp, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, capabilities drop `ALL` with none added, non-privileged), digest-pinned image and pod `imageID` containing `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`, and node containerd OCI runtime spec (UID/GID `65532`, `noNewPrivileges=true`, empty capabilities, read-only rootfs, seccomp `defaultAction=SCMP_ACT_ERRNO`). `/bin/sh`, `/bin/bash`, and `/bin/ash` exec probes failed as expected with executable-absent errors. No manifest or image changes were needed. Evidence: `docs/evidence/phase-2/2.3-runtime-security.txt`. **Next step is 2.4** (image size and vulnerability baseline).
- **Goal:** Verify the running pod is non-root, read-only, capability-free, seccomp-defaulted, digest-pinned, and has no usable shell.
- **Prerequisites:** Step 2.2 verified.
- **Primary artifacts:** `scripts/verify-runtime-security.sh`, evidence `2.3-runtime-security.txt`, `docs/IMAGE.md` security section.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.securityContext}' | jq -e '.runAsNonRoot == true and .seccompProfile.type == "RuntimeDefault"'
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].securityContext}' | jq -e '.allowPrivilegeEscalation == false and .readOnlyRootFilesystem == true and (.capabilities.drop | index("ALL"))'
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}' | grep -q '@sha256:'
  if kubectl --context kind-infraforge -n forge-dev exec deploy/forge-api -- /bin/sh -c 'id' >/dev/null 2>&1; then
    echo "ERROR: exec shell succeeded"; exit 1
  fi
  bash scripts/verify-runtime-security.sh
  ```
- **Failure/rollback:** Fix the manifest security context or image; if the app needs a writable path, mount a small `emptyDir` (never disable read-only rootfs globally). No cluster deletion.
- **Doc updates:** `docs/ARCHITECTURE.md` §9 (security posture), `docs/RUNBOOK.md` §2 (runtime checks), `docs/IMAGE.md`.

### 2.4 Establish image size and vulnerability baseline

- **Status:** Complete (2026-12-25 local / 2026-12-24 UTC; verified in WSL2 Ubuntu 26.04). Installed and verified pinned Trivy `v0.77.0` (`trivy_0.77.0_Linux-64bit.tar.gz`, SHA-256 `c9504e6ff8184b91e8e7266c84ad8538f76347f1e5488e07cb083855883cd9a6`), added `TRIVY_VERSION` to `scripts/versions.env`, extended `scripts/verify-tools.sh` (`--inventory` and `--strict`) to check Trivy and fail closed on mismatch, and added `scripts/scan-image.sh` (rejects `:latest`/untagged/invalid digest refs, verifies the pin, scans the local Docker image only with HIGH/CRITICAL `--exit-code 1`, no ignore options). Recorded `forge-api:0.2.0` baseline: `23,282,679` bytes, `14` layers, same digest `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98` from Step 2.2; Trivy DB version `2` (`UpdatedAt` 2026-12-24 19:11:03 UTC); `scan_image=passed` with **0 HIGH/CRITICAL findings** in `debian 13.8` (6 packages) and the Go binary. Argument validation, pin-mismatch refusal, finding-gate propagation, and missing-local-image-no-pull tests passed; no image rebuild or cluster changes. Evidence: `docs/evidence/phase-2/2.4-image-size.txt` and `docs/evidence/phase-2/2.4-trivy.txt`. **Next step is 2.5** (Phase 2 gate, check script, and baseline tag).
- **Goal:** Record image size/layers and run a local HIGH/CRITICAL vulnerability gate with a pinned Trivy version.
- **Prerequisites:** Step 2.2 verified; internet access for Trivy vulnerability DB.
- **Primary artifacts:** pinned `trivy` in `scripts/versions.env`/`docs/TOOLS.md`, `scripts/scan-image.sh`, evidence `2.4-image-size.txt` and `2.4-trivy.txt`, `docs/IMAGE.md` baseline table.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  trivy --version
  docker image inspect forge-api:0.2.0 --format 'size_bytes={{.Size}} layers={{len .RootFS.Layers}}' | tee docs/evidence/phase-2/2.4-image-size.txt
  bash scripts/scan-image.sh forge-api:0.2.0 2>&1 | tee docs/evidence/phase-2/2.4-trivy.txt
  ```
- **Failure/rollback:** `scripts/scan-image.sh` exits non-zero on HIGH/CRITICAL findings. Update the pinned builder/runtime base digest or dependency and rebuild; re-run 2.2 to pin the new digest. If no fix exists, stop and record the finding; do not add ignore rules or lower severity. No cluster changes.
- **Doc updates:** `docs/IMAGE.md` (size, layers, scan result, base image), `docs/TOOLS.md`, `CHANGELOG.md`.

### 2.5 Phase 2 gate, verification script, and tag

- **Goal:** Encode Phase 2 checks, verify exit criteria, capture evidence, and tag `phase-2-baseline`.
- **Prerequisites:** Steps 2.1–2.4 verified; artifacts committed.
- **Primary artifacts:** `scripts/verify-phase-2.sh`, `scripts/check-no-latest.sh` (scans manifests, chart values/templates, Dockerfiles, and workflow files for floating `latest` tags, untagged images, and unpinned references; ignores Markdown prose; exits non-zero on any match), evidence `2.5-phase-2-verify.txt`, tag `phase-2-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-2.sh
  bash scripts/verify-phase-2.sh 2>&1 | tee docs/evidence/phase-2/2.5-phase-2-verify.txt
  bash scripts/check-no-latest.sh
  git diff --check
  if ! git rev-parse -q --verify "refs/tags/phase-2-baseline" >/dev/null; then git tag -a phase-2-baseline -m "Phase 2 baseline"; fi
  test "$(git rev-list -n 1 phase-2-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix failed checks before tagging; remove only the local tag if it points at the wrong commit. If the digest changed after fixes, repeat 2.2/2.4. No cluster deletion.
- **Doc updates:** `README.md` (Phase 2 status), `ROADMAP.md`, `CHANGELOG.md`, `docs/evidence/README.md`, `docs/IMAGE.md` (final).

## Phase 3 — Kubernetes fundamentals and packaging

**Goal:** run `forge-api` as a properly configured Kubernetes workload with production-style probes, resources, security, ingress, and a Helm chart.
**Exit criteria:** a deleted pod is recreated; invalid readiness prevents readiness/rollout completion; requests/limits are applied; `helm upgrade --install` works in a clean namespace; HTTP works through ingress.
**Out of scope:** Argo CD/GitOps (Phase 4), CI (Phase 5), observability (Phase 7).

### 3.1 Environment namespaces, Pod Security, quotas, and limits

- **Goal:** Create `forge-dev`, `forge-staging`, and `forge-prod` with PSS `restricted` labels, plus per-namespace ResourceQuota and LimitRange.
- **Prerequisites:** Phase 2 gate passed; `forge-dev` exists from 1.4.
- **Primary artifacts:** `platform/namespaces/forge-{dev,staging,prod}.yaml`, `platform/policies/resourcequota.yaml`, `platform/policies/limitrange.yaml`, `scripts/verify-pss.sh`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubectl --context kind-infraforge apply -f platform/namespaces/
  for ns in forge-dev forge-staging forge-prod; do
    kubectl --context kind-infraforge get ns "$ns" --show-labels | grep -q 'pod-security.kubernetes.io/enforce=restricted'
    kubectl --context kind-infraforge -n "$ns" apply -f platform/policies/
    kubectl --context kind-infraforge -n "$ns" get resourcequota,limitrange
  done
  if PSS_ERR="$(kubectl --context kind-infraforge -n forge-dev run pss-test --image="${BUSYBOX_IMAGE}" --restart=Never --privileged --command -- true 2>&1)"; then
    kubectl --context kind-infraforge -n forge-dev delete pod pss-test --ignore-not-found
    echo "ERROR: privileged pod admitted under restricted PSS"; exit 1
  fi
  printf '%s\n' "$PSS_ERR" | grep -Eqi 'violates PodSecurity'
  kubectl --context kind-infraforge -n forge-dev delete pod pss-test --ignore-not-found
  bash scripts/verify-pss.sh
  ```
- **Failure/rollback:** If a privileged test pod is admitted, stop and fix namespace labels/PSS before continuing (do not weaken the policy). Delete only the test pod. Fix quota values if they block `forge-api` scheduling; record the chosen values in the manifest. Do not delete existing workload namespaces without capturing evidence.
- **Doc updates:** `docs/ARCHITECTURE.md` (isolation), `docs/RUNBOOK.md` §5.1 (quota checks), `docs/DECISIONS.md` ADR-0006.

### 3.2 Production-grade Deployment, Service, and ConfigMap

- **Goal:** Configure `forge-api` with 2 replicas, rolling update strategy, startup/liveness/readiness probes, explicit requests/limits, restricted securityContext, termination grace, ConfigMap-driven non-secret config, and a Service.
- **Prerequisites:** Step 3.1 verified; Phase 2 image digest.
- **Primary artifacts:** updated `workloads/forge-api/deploy/raw/{deployment,service,configmap}.yaml`, `workloads/forge-api/deploy/raw/kustomization.yaml` (optional), evidence `3.2-workload.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  kubectl --context kind-infraforge -n forge-dev apply -f workloads/forge-api/deploy/raw/
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" -eq 2
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].resources}' | jq -e '.requests.memory and .limits.memory and .requests.cpu and .limits.cpu'
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].readinessProbe.httpGet.path}' | grep -qx '/readyz'
  kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].livenessProbe.httpGet.path}' | grep -qx '/healthz'
  kubectl --context kind-infraforge -n forge-dev get pods -l app.kubernetes.io/name=forge-api -o wide
  ```
- **Failure/rollback:** Rollback with `kubectl --context kind-infraforge -n forge-dev rollout undo deploy/forge-api`; inspect `describe`/events. Do not remove probes, limits, or securityContext to make scheduling pass. If the Service selector is wrong, fix labels/selector in Git and re-apply.
- **Doc updates:** `docs/RUNBOOK.md` §2/§5.1, `docs/ARCHITECTURE.md` (workload component), `CHANGELOG.md`.

### 3.3 Ingress and local HTTP route

- **Goal:** Install a pinned, low-resource ingress-nginx controller on the kind node's `ingress-ready=true` label and route `forge.local` to `forge-api` on port 80.
- **Prerequisites:** Step 3.2 verified; `platform/kind/kind-config.yaml` labels the node `ingress-ready=true` and maps host ports 80/443; ports free.
- **Primary artifacts:** `platform/ingress/ingress-nginx-values.yaml` (hostPort enabled, nodeSelector `ingress-ready=true`, resource requests/limits, 1 replica), `workloads/forge-api/deploy/raw/ingress.yaml`, `scripts/verify-ingress.sh`, `INGRESS_NGINX_CHART_VERSION` in `scripts/versions.env`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  helm repo add ingress-nginx https://kubernetes.github.io/ingress-nginx
  helm repo update ingress-nginx
  helm upgrade --install ingress-nginx ingress-nginx/ingress-nginx \
    --namespace ingress-nginx --create-namespace --kube-context kind-infraforge \
    --version "${INGRESS_NGINX_CHART_VERSION}" \
    -f platform/ingress/ingress-nginx-values.yaml --wait --timeout 5m
  kubectl --context kind-infraforge -n ingress-nginx rollout status deploy/ingress-nginx-controller --timeout=180s
  kubectl --context kind-infraforge -n forge-dev apply -f workloads/forge-api/deploy/raw/ingress.yaml
  curl -fsS -H 'Host: forge.local' http://localhost/healthz
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  curl -fsS -H 'Host: forge.local' http://localhost/version | jq -e '.version'
  curl -fsS -H 'Host: forge.local' http://localhost/ | grep -q 'InfraForge'
  bash scripts/verify-ingress.sh
  ```
- **Failure/rollback:** Rollback: `helm uninstall ingress-nginx -n ingress-nginx --kube-context kind-infraforge` and `kubectl --context kind-infraforge delete -f workloads/forge-api/deploy/raw/ingress.yaml`. If `localhost` refuses, check kind port mappings and `ss -ltn` for host port conflicts; if the node lacks `ingress-ready=true`, update the kind config and recreate the cluster (Phase 3 has no GitOps state yet), then re-run 3.2. Do not change `forge.local` to a public host.
- **Doc updates:** `README.md` (ingress smoke), `docs/RUNBOOK.md` §2/§5.3, `docs/DECISIONS.md` (ingress + PSS note), `CHANGELOG.md`.

### 3.4 Helm chart and environment values

- **Goal:** Package the workload as a Helm chart with configurable image digest, replicas, resources, probes, ingress, and env values; lint and validate rendered manifests. Image values expose `image.repository` and `image.digest` and render as `repository@digest` so Phase 5 promotion can update `image.digest` only.
- **Prerequisites:** Step 3.3 verified; Helm and kubeconform working.
- **Primary artifacts:** `charts/forge-api/Chart.yaml`, `values.yaml`, `templates/{deployment,service,configmap,ingress}.yaml`, `charts/forge-api/values.schema.json` (recommended), `charts/forge-api/environments/{dev,staging,prod}/values.yaml`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  helm lint charts/forge-api
  for env in dev staging prod; do
    helm template forge-api charts/forge-api -f "charts/forge-api/environments/${env}/values.yaml" \
      | kubeconform -strict -summary -ignore-missing-schemas
  done
  # Replace raw manifests with the Helm release (forges ownership labels):
  kubectl --context kind-infraforge -n forge-dev delete -f workloads/forge-api/deploy/raw/ --ignore-not-found
  helm upgrade --install forge-api charts/forge-api -n forge-dev \
    -f charts/forge-api/environments/dev/values.yaml --kube-context kind-infraforge --wait --timeout 5m
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  bash scripts/check-no-latest.sh
  ```
- **Failure/rollback:** If Helm install conflicts, inspect ownership labels and remove only the conflicting raw resources; roll back with `helm rollback forge-api -n forge-dev --kube-context kind-infraforge` or `helm uninstall forge-api -n forge-dev --kube-context kind-infraforge` and re-apply raw manifests. Do not commit rendered secrets. If `helm template` fails schema validation, fix the chart/values.
- **Doc updates:** `docs/ARCHITECTURE.md` (chart/values boundary), `docs/RUNBOOK.md` §5.1 (Helm rollback), `docs/GITOPS.md` (draft values layout; finalized in Phase 4), `CHANGELOG.md`.

### 3.5 Resilience: pod recreation and invalid-readiness rollout

- **Goal:** Demonstrate that a deleted pod is recreated and that an invalid readiness probe prevents a rollout from completing; restore the good state.
- **Prerequisites:** Step 3.4 verified (Helm release `forge-api` in `forge-dev`); Argo CD not yet installed (no self-heal interference).
- **Primary artifacts:** `scripts/test-resilience.sh`, evidence `3.5-resilience.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  POD="$(kubectl --context kind-infraforge -n forge-dev get pod -l app.kubernetes.io/name=forge-api -o jsonpath='{.items[0].metadata.name}')"
  kubectl --context kind-infraforge -n forge-dev delete pod "$POD"
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.status.readyReplicas}')" -eq 2
  kubectl --context kind-infraforge -n forge-dev patch deploy forge-api --type=json \
    -p='[{"op":"replace","path":"/spec/template/spec/containers/0/readinessProbe/httpGet/path","value":"/notready"}]'
  if kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=45s; then
    echo "ERROR: rollout with invalid readiness unexpectedly completed"; exit 1
  fi
  kubectl --context kind-infraforge -n forge-dev get pods -l app.kubernetes.io/name=forge-api \
    -o jsonpath='{range .items[*]}{.metadata.name}{" ready="}{range .status.conditions[?(@.type=="Ready")]}{.status}{end}{"\n"}{end}'
  kubectl --context kind-infraforge -n forge-dev rollout undo deploy/forge-api
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  bash scripts/check-no-latest.sh
  ```
- **Failure/rollback:** Always finish with `rollout undo` and a successful rollout status. If the bad ReplicaSet remains, delete only its pods after undo or `kubectl --context kind-infraforge -n forge-dev rollout restart deploy/forge-api`. Do not delete the namespace or Helm release unless the release is corrupted.
- **Doc updates:** `docs/RUNBOOK.md` §5.1 (readiness failure), `docs/evidence/README.md` (phase 3 entry), `CHANGELOG.md`.

### 3.6 Phase 3 gate, clean-namespace Helm install, and tag

- **Goal:** Prove a clean-cluster-style Helm install in an isolated namespace, verify exit criteria, and tag `phase-3-baseline`.
- **Prerequisites:** Steps 3.1–3.5 verified; `forge-dev` healthy.
- **Primary artifacts:** `scripts/verify-phase-3.sh` (PSS/quotas, Helm release health, ingress smoke, clean install check), evidence `3.6-phase-3-verify.txt`, tag `phase-3-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-3.sh
  kubectl --context kind-infraforge create namespace forge-clean --dry-run=client -o yaml \
    | kubectl --context kind-infraforge apply -f -
  kubectl --context kind-infraforge label namespace forge-clean \
    pod-security.kubernetes.io/enforce=restricted pod-security.kubernetes.io/audit=restricted pod-security.kubernetes.io/warn=restricted --overwrite
  helm upgrade --install forge-api-clean charts/forge-api -n forge-clean \
    --set ingress.enabled=false --set fullnameOverride=forge-api-clean \
    -f charts/forge-api/environments/dev/values.yaml --kube-context kind-infraforge --wait --timeout 5m
  kubectl --context kind-infraforge -n forge-clean rollout status deploy/forge-api-clean --timeout=180s
  kubectl --context kind-infraforge -n forge-clean port-forward svc/forge-api-clean 18081:80 >/tmp/forge-clean-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 2
  curl -fsS http://localhost:18081/healthz
  curl -fsS http://localhost:18081/readyz
  kill "$PF_PID"
  helm uninstall forge-api-clean -n forge-clean --kube-context kind-infraforge
  kubectl --context kind-infraforge delete namespace forge-clean --wait=true
  bash scripts/verify-phase-3.sh 2>&1 | tee docs/evidence/phase-3/3.6-phase-3-verify.txt
  git diff --check
  if ! git rev-parse -q --verify "refs/tags/phase-3-baseline" >/dev/null; then git tag -a phase-3-baseline -m "Phase 3 baseline"; fi
  test "$(git rev-list -n 1 phase-3-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** If the clean install fails, fix the chart/values and rerun; delete `forge-clean` namespace and release before retrying. If the gate fails, do not tag; fix the failing check. Remove only the local tag if it points at the wrong commit.
- **Doc updates:** `README.md` (Phase 3 status/Helm quickstart), `ROADMAP.md`, `CHANGELOG.md`, `docs/evidence/README.md`, `docs/GITOPS.md`.

## Phase 4 — GitOps delivery

**Goal:** make Git the source of truth for deployed configuration and application state.
**Exit criteria:** a version/config change in Git updates the cluster without manual workload applies; a manual edit is detected and reconciled back; `git revert` rollback is verified; a sealed secret decrypts in-cluster.
**Prerequisite external setup:** a reachable GitHub remote for this monorepo must exist before Step 4.2 (public repo recommended; private requires a repo credential secret). Record `GITOPS_REPO_URL` in `scripts/versions.env`.
**Out of scope:** CI image building/signing (Phase 5), observability (Phase 7).

### 4.1 Install pinned Argo CD and CLI (low-resource profile)

- **Goal:** Install Argo CD via Helm with pinned chart/CLI versions, reduced resources, and unused components disabled; expose only via port-forward.
- **Prerequisites:** Phase 3 gate passed; Helm working; `kubectl` context `kind-infraforge`.
- **Primary artifacts:** `platform/argocd/values.yaml` (disable dex/notifications/ApplicationSet, resource requests/limits, ClusterIP services, `timeout.reconciliation: 30s`), `scripts/argocd-install.sh`, `ARGOCD_CHART_VERSION` + `ARGOCD_VERSION` in `scripts/versions.env`, pinned `argocd` CLI, `docs/TOOLS.md` update.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  argocd version --client
  helm repo add argo https://argoproj.github.io/argo-helm
  helm repo update argo
  helm search repo argo/argo-cd --version "${ARGOCD_CHART_VERSION}" | grep -q "${ARGOCD_CHART_VERSION}"
  helm upgrade --install argocd argo/argo-cd --namespace argocd --create-namespace \
    --kube-context kind-infraforge --version "${ARGOCD_CHART_VERSION}" \
    -f platform/argocd/values.yaml --wait --timeout 10m
  kubectl --context kind-infraforge -n argocd rollout status deploy/argocd-server --timeout=180s
  kubectl --context kind-infraforge -n argocd get pods
  kubectl --context kind-infraforge -n argocd get svc argocd-server -o jsonpath='{.spec.type}' | grep -qx ClusterIP
  kubectl --context kind-infraforge -n argocd get configmap argocd-cm -o jsonpath='{.data.timeout\.reconciliation}' | grep -qx '30s'
  ```
- **Failure/rollback:** If pods OOM/restart, reduce limits/replicas per ADR-0002 or stop and record evidence; do not disable Argo CD health checks. Rollback: `helm uninstall argocd -n argocd --kube-context kind-infraforge` (delete namespace only if needed). Workload in `forge-dev` is unaffected.
- **Doc updates:** `docs/TOOLS.md` (argocd CLI/chart version), `docs/RUNBOOK.md` §3 (Argo CD access), `docs/DECISIONS.md` ADR-0007.

### 4.2 App-of-apps root Application and `forge-dev` Application

- **Goal:** Create the root Application that manages child Applications, plus the `forge-dev` Application; verify Argo CD syncs the dev workload from Git.
- **Prerequisites:** Step 4.1 verified; chart + `environments/dev/values.yaml` committed and pushed; reachable GitHub remote; `GITOPS_REPO_URL` and `GITOPS_TARGET_REVISION` (default `main`) in `scripts/versions.env`; before enabling auto-sync, remove the Phase 3 manual Helm release record (`kubectl --context kind-infraforge -n forge-dev delete secret -l owner=helm,name=forge-api --ignore-not-found`) so Argo CD becomes the sole owner of the live resources without deleting them.
- **Primary artifacts:** `gitops/bootstrap/root-app.yaml`, `gitops/apps/forge-dev.yaml`, `scripts/argocd-port-forward.sh` (optional helper), `docs/GITOPS.md`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubectl --context kind-infraforge apply -f gitops/bootstrap/root-app.yaml
  kubectl --context kind-infraforge -n argocd get applications
  kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  ARGO_PASS="$(kubectl --context kind-infraforge -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  argocd login localhost:8080 --insecure --username admin --password "$ARGO_PASS"
  argocd app list
  argocd app get root
  argocd app wait forge-dev --health --timeout 300
  kubectl --context kind-infraforge -n forge-dev get deploy,svc,ingress
  ```
- **Failure/rollback:** If root sync fails, inspect `argocd app get root` and child app conditions; first fix repo URL/revision/path. Rollback: `argocd app delete root --cascade=false --yes`, then delete only the child Applications; do not delete namespaces. Do not commit `GITOPS_REPO_URL` with embedded credentials. Never leave `main` pointing to an unverified chart.
- **Doc updates:** `docs/GITOPS.md` (repo URL/revision, app tree, sync policy), `docs/ARCHITECTURE.md` (GitOps flow), `docs/RUNBOOK.md` §5.3, `CHANGELOG.md`.

### 4.3 Environment overlays, staging/prod apps, and digest pinning

- **Goal:** Define per-environment values (image digest, replicas, resources, host, chaos disabled in prod), add staging/prod Applications, and verify all environments via Git.
- **Prerequisites:** Step 4.2 verified; digest-pinned image available to the cluster; ingress controller serving `forge.local`.
- **Primary artifacts:** `charts/forge-api/environments/{dev,staging,prod}/values.yaml`, `gitops/apps/forge-staging.yaml`, `gitops/apps/forge-prod.yaml`, updated `gitops/apps/forge-dev.yaml`, `scripts/verify-envs.sh`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/verify-envs.sh
  for env in dev staging prod; do
    helm template forge-api charts/forge-api -f "charts/forge-api/environments/${env}/values.yaml" \
      | kubeconform -strict -summary -ignore-missing-schemas
  done
  bash scripts/verify-envs.sh
  bash scripts/check-no-latest.sh
  kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  ARGO_PASS="$(kubectl --context kind-infraforge -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  argocd login localhost:8080 --insecure --username admin --password "$ARGO_PASS"
  argocd app wait forge-dev --health --timeout 300
  argocd app wait forge-staging --health --timeout 300
  argocd app wait forge-prod --health --timeout 300
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  curl -fsS -H 'Host: staging.forge.local' http://localhost/readyz
  curl -fsS -H 'Host: prod.forge.local' http://localhost/readyz
  test "$(curl -sS -o /dev/null -w '%{http_code}' -X POST -H 'Host: prod.forge.local' http://localhost/chaos)" = "404"
  ```
- **Failure/rollback:** If prod admits `POST /chaos`, stop and set `chaos.enabled: false` in prod values; re-sync and re-test. Roll back a bad env with `git revert` (preferred) or `argocd app rollback <app>`; never hand-edit live env values. On 4 GB, if scheduling fails, reduce replicas per constrained profile and record it.
- **Doc updates:** `docs/GITOPS.md` (env table: host, replicas, resources, chaos flag), `docs/ARCHITECTURE.md` (environment model), `docs/RUNBOOK.md` §2, `docs/DECISIONS.md` ADR-0006.

### 4.4 Drift detection and self-healing demonstration

- **Goal:** Manually change the live `forge-dev` replica count, observe Argo CD detect drift, and prove self-heal restores the Git-defined value.
- **Prerequisites:** Step 4.3 verified; Argo CD self-heal enabled for `forge-dev`; Argo CD CLI login helper available.
- **Primary artifacts:** `scripts/test-drift.sh`, evidence `4.4-drift.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  kubectl --context kind-infraforge -n forge-dev scale deploy forge-api --replicas=1
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" -eq 1
  kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  ARGO_PASS="$(kubectl --context kind-infraforge -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  argocd login localhost:8080 --insecure --username admin --password "$ARGO_PASS"
  argocd app get forge-dev --refresh
  REPLICAS=0
  for i in $(seq 1 30); do
    REPLICAS="$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')"
    test "$REPLICAS" = "2" && break
    sleep 2
  done
  test "$REPLICAS" = "2"
  argocd app wait forge-dev --health --timeout 300
  bash scripts/test-drift.sh 2>&1 | tee docs/evidence/phase-4/4.4-drift.txt
  ```
- **Failure/rollback:** If self-heal does not restore 2 replicas, check the Application `syncPolicy.automated.selfHeal` in Git, fix and sync, then re-run. Manual recovery: `argocd app sync forge-dev`; verify `Synced/Healthy`. Do not leave self-heal disabled. No cluster deletion.
- **Doc updates:** `docs/GITOPS.md` (drift procedure), `docs/RUNBOOK.md` §5.3, `docs/evidence/README.md`.

### 4.5 Declarative rollback via `git revert`

- **Goal:** Prove a Git change reaches the cluster automatically and `git revert` restores the previous declarative state without manual workload edits.
- **Prerequisites:** Step 4.4 verified; `git push` access to the tracked repository branch; clean working tree except this step's changes.
- **Primary artifacts:** `scripts/test-git-revert.sh`, evidence `4.5-git-revert.txt`, two Git commits (temporary change + revert).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  # Change a benign value in Git (dev replicas 2 -> 3), commit, push:
  yq -i '.replicaCount = 3' charts/forge-api/environments/dev/values.yaml
  git add charts/forge-api/environments/dev/values.yaml
  git commit -m "test: temporary dev replica bump for rollback drill"
  git push
  # Wait for Argo CD to reconcile to 3 replicas (refresh triggers auto-sync):
  kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443 >/tmp/argocd-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  ARGO_PASS="$(kubectl --context kind-infraforge -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d)"
  argocd login localhost:8080 --insecure --username admin --password "$ARGO_PASS"
  argocd app get forge-dev --refresh
  for i in $(seq 1 30); do test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" = "3" && break; sleep 2; done
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" = "3"
  # Declarative rollback:
  git revert --no-edit HEAD
  git push
  argocd app get forge-dev --refresh
  for i in $(seq 1 30); do test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" = "2" && break; sleep 2; done
  test "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')" = "2"
  argocd app wait forge-dev --health --timeout 300
  bash scripts/test-git-revert.sh 2>&1 | tee docs/evidence/phase-4/4.5-git-revert.txt
  ```
- **Failure/rollback:** If the temporary commit was pushed but not reverted, run `git revert --no-edit <temp-sha>` and push; verify 2 replicas. If Argo CD does not sync, inspect `argocd app get forge-dev` and repo connectivity; use `argocd app sync forge-dev` only as a recovery action and record it. Never leave the temporary `replicaCount: 3` on `main`.
- **Doc updates:** `docs/GITOPS.md` (rollback procedure), `docs/RUNBOOK.md` §5.2/§5.3, `docs/evidence/README.md`, `CHANGELOG.md`.

### 4.6 Sealed Secrets controller and sealed demo secret

- **Goal:** Install a pinned Sealed Secrets controller, seal one demo secret for `forge-dev`, commit only the `SealedSecret`, and verify Argo CD decrypts it in-cluster.
- **Prerequisites:** Step 4.1–4.5 verified; `kubeseal` pinned (install in this step, record in `docs/TOOLS.md`); `git push` access; Argo CD running.
- **Primary artifacts:** `platform/sealed-secrets/values.yaml` (low-resource requests/limits), `SEALED_SECRETS_CHART_VERSION`/`KUBESEAL_VERSION` in `scripts/versions.env`, `gitops/apps/forge-secrets.yaml`, `gitops/secrets/forge-dev-demo-sealedsecret.yaml`, `docs/RUNBOOK.md` key-backup procedure.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubeseal --version
  helm repo add sealed-secrets https://bitnami-labs.github.io/sealed-secrets
  helm repo update sealed-secrets
  helm upgrade --install sealed-secrets sealed-secrets/sealed-secrets --namespace sealed-secrets --create-namespace \
    --kube-context kind-infraforge --version "${SEALED_SECRETS_CHART_VERSION}" \
    -f platform/sealed-secrets/values.yaml --wait --timeout 5m
  kubectl --context kind-infraforge -n sealed-secrets wait --for=condition=available deploy --all --timeout=180s
  SECRET_VALUE="$(openssl rand -hex 24)"
  kubectl --context kind-infraforge -n forge-dev create secret generic forge-api-demo \
    --from-literal=api-key="$SECRET_VALUE" --dry-run=client -o yaml \
    | kubeseal --controller-namespace sealed-secrets --controller-name sealed-secrets --format yaml \
    > gitops/secrets/forge-dev-demo-sealedsecret.yaml
  unset SECRET_VALUE
  git add gitops/secrets/forge-dev-demo-sealedsecret.yaml gitops/apps/forge-secrets.yaml
  git commit -m "feat: add sealed dev demo secret"
  git push
  for i in $(seq 1 45); do kubectl --context kind-infraforge -n forge-dev get secret forge-api-demo >/dev/null 2>&1 && break; sleep 2; done
  kubectl --context kind-infraforge -n forge-dev get secret forge-api-demo >/dev/null
  test "$(kubectl --context kind-infraforge -n forge-dev get secret forge-api-demo -o jsonpath='{.data.api-key}' | base64 -d | wc -c)" -ge 32
  kubectl --context kind-infraforge -n argocd get application forge-secrets -o jsonpath='{.status.sync.status}' | grep -qx Synced
  if git grep -q '^kind: Secret$' -- .; then echo "ERROR: plaintext Secret manifest committed"; exit 1; fi
  ```
- **Failure/rollback:** If `forge-api-demo` does not appear, check `kubectl --context kind-infraforge -n argocd describe application forge-secrets`, sealed-secrets controller logs, and that `kubeseal` used namespace `forge-dev` and controller name `sealed-secrets`. If a plaintext Secret was ever staged/committed, remove it, rotate the value, and re-seal. Rollback: delete `gitops/apps/forge-secrets.yaml` and the sealed secret via Git; back up the controller key before uninstalling. Never print or commit the secret value or controller key.
- **Doc updates:** `docs/DECISIONS.md` ADR-0009, `docs/RUNBOOK.md` §5.8 (key backup/restore), `docs/ARCHITECTURE.md` §4 (state boundary), `CHANGELOG.md`.

### 4.7 Phase 4 gate, verification script, and tag

- **Goal:** Verify GitOps exit criteria, encode checks, capture evidence, and tag `phase-4-baseline`.
- **Prerequisites:** Steps 4.1–4.6 verified; Argo CD apps synced; secret decrypts.
- **Primary artifacts:** `scripts/verify-phase-4.sh` (Argo CD Applications `Synced/Healthy`, `forge-dev` ready, drift/rollback evidence files exist, sealed secret exists, no plaintext `Secret`/`latest` in Git), evidence `4.7-phase-4-verify.txt`, tag `phase-4-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-4.sh
  bash scripts/verify-phase-4.sh 2>&1 | tee docs/evidence/phase-4/4.7-phase-4-verify.txt
  bash scripts/check-no-latest.sh
  test "$(kubectl --context kind-infraforge -n argocd get applications -o jsonpath='{range .items[*]}{.status.sync.status}{"\n"}{end}' | sort -u)" = "Synced"
  git diff --check
  if ! git rev-parse -q --verify "refs/tags/phase-4-baseline" >/dev/null; then git tag -a phase-4-baseline -m "Phase 4 baseline"; fi
  test "$(git rev-list -n 1 phase-4-baseline)" = "$(git rev-parse HEAD)"
  test -z "$(git status --porcelain)"
  ```
- **Failure/rollback:** Fix any OutOfSync/unhealthy app before tagging (inspect `argocd app get`, events, controller logs). Do not tag with a dirty tree. Remove only the local tag if it points at the wrong commit. If rollback evidence is missing, repeat 4.4/4.5 and recapture; no cluster deletion.
- **Doc updates:** `README.md` (Phase 4 status/GitOps), `ROADMAP.md`, `docs/GITOPS.md` (final), `docs/evidence/README.md`, `CHANGELOG.md`.

## Phase 5 — CI and software supply-chain security

**Goal:** make every deployable artifact tested, scanned, signed, and traceable to its source.
**Exit criteria:** an image that violates the defined policy is blocked before deployment; the deployed digest traces to a source commit and CI run; signing and verification are documented and repeatable; promotion requires a reviewed PR.
**Prerequisites:** Phase 4 gate passed; GitHub remote exists; `gh` authenticated locally (`gh auth status`); repository is public or GHCR pull credentials are handled. Record `GITHUB_REPOSITORY` (`owner/repo`) in `scripts/versions.env`.
**Out of scope:** cloud signing keys, multi-arch builds, SLSA attestations, Renovate (stretch).

### 5.1 CI workflow skeleton: lint, test, build

- **Goal:** Add a least-privilege GitHub Actions workflow that runs formatting/lint/tests, validates Helm manifests and `no-latest`, and builds the image on PR/push without pushing.
- **Prerequisites:** Phase 4 gate; GitHub repo configured; `gh` and `actionlint` pinned (install in this step, record in `docs/TOOLS.md`); `GITHUB_REPOSITORY` in `scripts/versions.env`.
- **Primary artifacts:** `.github/workflows/ci.yaml` (jobs `lint-test`, `build-image`; permissions `contents: read`; actions pinned by SHA), `scripts/check-no-latest.sh` (if not already created), `scripts/ci-local.sh`, `docs/CI.md` (draft).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  actionlint .github/workflows/ci.yaml
  bash scripts/check-no-latest.sh
  bash -n scripts/ci-local.sh
  gh repo view "$GITHUB_REPOSITORY" --json nameWithOwner -q .nameWithOwner | grep -qx "$GITHUB_REPOSITORY"
  git add .github/workflows/ci.yaml scripts/check-no-latest.sh scripts/ci-local.sh docs/CI.md
  git commit -m "ci: add lint, test, and build workflow"
  git push
  gh workflow list --repo "$GITHUB_REPOSITORY"
  RUN_ID="$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yaml --branch main --limit 1 --json databaseId -q '.[0].databaseId')"
  gh run watch "$RUN_ID" --repo "$GITHUB_REPOSITORY" --exit-status
  ```
- **Failure/rollback:** Inspect failures with `gh run view "$RUN_ID" --repo "$GITHUB_REPOSITORY" --log-failed` and fix the code/workflow. Do not add `continue-on-error`, `|| true`, skipped tests, or unpinned actions. To roll back, revert the workflow commit and push. No cluster changes.
- **Doc updates:** `docs/CI.md` (workflow diagram, triggers, permissions, job names), `docs/TOOLS.md` (`gh`, `actionlint` versions), `CHANGELOG.md`.

### 5.2 Trivy gate, Syft SBOM, and artifact publishing

- **Goal:** Extend CI with a blocking Trivy HIGH/CRITICAL scan, SPDX JSON SBOM via Syft, and uploaded artifacts; verify artifacts locally as well.
- **Prerequisites:** Step 5.1 verified; `syft` pinned (install in this step); Trivy pinned from 2.4; `actions/upload-artifact`, `aquasecurity/trivy-action`, `anchore/sbom-action` pinned by SHA.
- **Primary artifacts:** updated `.github/workflows/ci.yaml` (job `scan-sbom`; artifact names `sbom` and `trivy-report`; `permissions: contents: read`), `docs/CI.md` (gate policy).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  syft version
  syft forge-api:0.2.0 -o spdx-json > /tmp/forge-api.spdx.json
  jq -e '.spdxVersion and (.packages | length > 0)' /tmp/forge-api.spdx.json
  actionlint .github/workflows/ci.yaml
  git add .github/workflows/ci.yaml docs/CI.md && git commit -m "ci: add trivy gate and syft sbom" && git push
  RUN_ID="$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yaml --branch main --limit 1 --json databaseId -q '.[0].databaseId')"
  gh run watch "$RUN_ID" --repo "$GITHUB_REPOSITORY" --exit-status
  rm -rf /tmp/infraforge-sbom && gh run download "$RUN_ID" --repo "$GITHUB_REPOSITORY" --name sbom -D /tmp/infraforge-sbom
  jq -e '.spdxVersion and (.packages | length > 0)' /tmp/infraforge-sbom/*.spdx.json
  gh run download "$RUN_ID" --repo "$GITHUB_REPOSITORY" --name trivy-report -D /tmp/infraforge-trivy
  ls -l /tmp/infraforge-trivy
  ```
- **Failure/rollback:** If Trivy finds HIGH/CRITICAL, fix the base/dependency locally, rebuild, re-pin digest (2.2), and re-run; never lower severity or add ignore rules. If the scan job fails due to a transient DB error, retry the run once and record it. Roll back the workflow commit if the pipeline itself is broken; do not merge a bypass.
- **Doc updates:** `docs/CI.md` (scan policy, SBOM artifact, failure behavior), `docs/DECISIONS.md` ADR-0008, `CHANGELOG.md`.

### 5.3 Keyless Cosign signing and verification

- **Goal:** Sign the pushed image digest with Cosign keyless OIDC on `main`, verify the signature from the host with the expected workflow identity, and publish the digest + signature evidence.
- **Prerequisites:** Steps 5.1–5.2 verified; GHCR package exists; workflow job `sign-publish` has `id-token: write` and `packages: write` scoped to that job only; `cosign` pinned (install in this step).
- **Primary artifacts:** updated `.github/workflows/ci.yaml` (push to GHCR, `cosign sign --yes`, upload `image-digest` artifact), `scripts/verify-signature.sh`, `docs/CI.md` (signing/verification commands).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  cosign version
  actionlint .github/workflows/ci.yaml
  git add .github/workflows/ci.yaml scripts/verify-signature.sh docs/CI.md
  git commit -m "ci: publish and sign image digest with cosign"
  git push
  RUN_ID="$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yaml --branch main --limit 1 --json databaseId -q '.[0].databaseId')"
  gh run watch "$RUN_ID" --repo "$GITHUB_REPOSITORY" --exit-status
  rm -rf /tmp/infraforge-digest && gh run download "$RUN_ID" --repo "$GITHUB_REPOSITORY" --name image-digest -D /tmp/infraforge-digest
  export DIGEST="$(tr -d '\r\n' < /tmp/infraforge-digest/image-digest.txt)"
  export IMAGE_REPO="ghcr.io/${GITHUB_REPOSITORY%%/*}/forge-api"
  cosign verify "${IMAGE_REPO}@${DIGEST}" \
    --certificate-identity-regexp "^https://github.com/${GITHUB_REPOSITORY}/.github/workflows/ci.yaml@refs/heads/main$" \
    --certificate-oidc-issuer "https://token.actions.githubusercontent.com"
  bash scripts/verify-signature.sh "${IMAGE_REPO}@${DIGEST}"
  ```
- **Failure/rollback:** If verification fails, confirm the signing job ran on `main` (not a PR), the workflow filename/ref match the identity regexp, and `id-token: write` is present only on the signing job. Re-run the workflow; do not switch to long-lived keys or unsigned images. Roll back by reverting the workflow commit. No cluster changes.
- **Doc updates:** `docs/CI.md` (keyless signing, identity, verification), `docs/ARCHITECTURE.md` §5 (trust boundary), `docs/TOOLS.md` (`cosign` version), `CHANGELOG.md`.

### 5.4 Publish digest and open a GitOps promotion PR

- **Goal:** Have CI publish the signed image digest + metadata, then use a human-in-the-loop promotion script to open a PR that updates the `dev` environment digest; merge, let Argo CD sync, and verify.
- **Prerequisites:** Step 5.3 verified; chart templates render `image.repository` and `image.digest` as `repository@digest` (adjust chart/values if Phase 3 used another shape and re-run `helm lint`/`kubeconform`); GHCR package is public or pull credentials exist; `gh` auth can open/merge PRs.
- **Primary artifacts:** `scripts/promote-digest.sh` (branch, yq update of `charts/forge-api/environments/<env>/values.yaml`, commit, push, `gh pr create`, writes `dist/promotion-pr.txt`), updated CI artifact `image-digest` containing `image-digest.txt` + `image-metadata.json` (source commit, run id, digest), `docs/CI.md` promotion section.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  RUN_ID="$(gh run list --repo "$GITHUB_REPOSITORY" --workflow ci.yaml --branch main --status success --limit 1 --json databaseId -q '.[0].databaseId')"
  rm -rf /tmp/infraforge-digest && gh run download "$RUN_ID" --repo "$GITHUB_REPOSITORY" --name image-digest -D /tmp/infraforge-digest
  export DIGEST="$(tr -d '\r\n' < /tmp/infraforge-digest/image-digest.txt)"
  export IMAGE_REPO="ghcr.io/${GITHUB_REPOSITORY%%/*}/forge-api"
  jq -e --arg d "$DIGEST" '.digest == $d and (.source_commit | length > 0)' /tmp/infraforge-digest/image-metadata.json
  bash scripts/promote-digest.sh --env dev --repository "$IMAGE_REPO" --digest "$DIGEST" --run-id "$RUN_ID"
  PR_NUMBER="$(tr -d '\r\n' < dist/promotion-pr.txt)"
  gh pr checks "$PR_NUMBER" --repo "$GITHUB_REPOSITORY" --watch
  gh pr merge "$PR_NUMBER" --repo "$GITHUB_REPOSITORY" --squash --delete-branch
  IMAGE=""
  for i in $(seq 1 60); do
    IMAGE="$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}')"
    if [ "$IMAGE" = "${IMAGE_REPO}@${DIGEST}" ]; then break; fi
    sleep 2
  done
  test "$IMAGE" = "${IMAGE_REPO}@${DIGEST}"
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  ```
- **Failure/rollback:** If PR checks fail, fix and re-run via a new commit/branch; do not merge red. If Argo CD does not sync, inspect `argocd app get forge-dev` and repo connectivity. If the pod is `ImagePullBackOff`, make the GHCR package public or create a sealed pull secret; never fall back to a tag. Rollback: close the PR, or revert the merge commit and let Argo CD restore the previous digest.
- **Doc updates:** `docs/CI.md` (promotion flow + PR template), `docs/GITOPS.md` (digest promotion), `docs/RUNBOOK.md` §5.1/§5.2, `docs/evidence/README.md`, `CHANGELOG.md`.

### 5.5 Policy gate, branch protection, and violation test

- **Goal:** Protect `main` with required checks and least-privilege workflow permissions, then prove a policy-violating PR fails a check and cannot merge.
- **Prerequisites:** Step 5.4 verified; workflow job names/check contexts are stable; `gh` has admin access to the repo; workflow top-level permissions are `contents: read` with job-scoped write permissions only for push/sign.
- **Primary artifacts:** `.github/workflows/ci.yaml` permissions + `check-no-latest` invocation, `docs/CI.md` (branch protection and policy policy), evidence `5.5-policy-gate.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  gh api -X PUT "repos/${GITHUB_REPOSITORY}/branches/main/protection" -H "Accept: application/vnd.github+json" --input - <<'JSON'
  {
    "required_status_checks": {"strict": true, "contexts": ["lint-test", "build-image", "scan-sbom"]},
    "enforce_admins": true,
    "required_pull_request_reviews": {"required_approving_review_count": 0, "dismiss_stale_reviews": true},
    "restrictions": null,
    "required_linear_history": true,
    "allow_force_pushes": false,
    "allow_deletions": false
  }
  JSON
  gh api "repos/${GITHUB_REPOSITORY}/branches/main/protection" \
    | jq -e '.required_status_checks.strict == true and (.required_status_checks.contexts | sort) == (["build-image","lint-test","scan-sbom"] | sort) and .enforce_admins.enabled == true'
  # Violation test: open a PR that introduces an untagged (implicit latest) image and assert checks fail.
  git checkout -b test/policy-violation
  printf 'apiVersion: v1\nkind: Pod\nmetadata:\n  name: policy-violation\nspec:\n  containers:\n    - name: bad\n      image: busybox\n' > tests/policy-violation.yaml
  git add tests/policy-violation.yaml && git commit -m "test: policy violation do not merge" && git push -u origin test/policy-violation
  PR_URL="$(gh pr create --repo "$GITHUB_REPOSITORY" --title "test: policy violation (do not merge)" --body "Verifies the no-latest gate blocks merge." --base main --head test/policy-violation)"
  if gh pr checks "$PR_URL" --repo "$GITHUB_REPOSITORY" --watch; then
    echo "ERROR: violating PR passed checks"; gh pr close "$PR_URL" --repo "$GITHUB_REPOSITORY" --delete-branch; exit 1
  fi
  gh pr close "$PR_URL" --repo "$GITHUB_REPOSITORY" --delete-branch
  git checkout main && git pull --ff-only
  ```
- **Failure/rollback:** If check names differ, run `gh pr checks <pr>` on a known PR and update the protection contexts to the actual job contexts; do not remove required checks. Always close the violation PR and delete its branch. If protection locks out legitimate merges, fix the check names/required contexts; do not disable `enforce_admins` or branch protection. No cluster changes.
- **Doc updates:** `docs/CI.md` (branch protection, required checks, violation test), `docs/DECISIONS.md` ADR-0008/0014, `docs/RUNBOOK.md` §0 (guardrails).

### 5.6 Dependabot and end-to-end traceability record

- **Goal:** Add dependency update configuration and record a trace from source commit → CI run → signed digest → deployed pod.
- **Prerequisites:** Step 5.5 verified; `GITHUB_REPOSITORY`, `IMAGE_REPO`, promoted image metadata available.
- **Primary artifacts:** `.github/dependabot.yml` (Go modules, GitHub Actions, Docker in `/workloads/forge-api`), `scripts/trace-deployed.sh`, `docs/CI.md` traceability section, evidence `5.6-traceability.txt`, promotion metadata in `dist/` (gitignored).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  yq -e '.version == 2 and (.updates | length >= 3)' .github/dependabot.yml
  gh api "repos/${GITHUB_REPOSITORY}/contents/.github/dependabot.yml" --jq '.path' | grep -qx '.github/dependabot.yml'
  CURRENT_IMAGE="$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}')"
  bash scripts/trace-deployed.sh "$CURRENT_IMAGE" 2>&1 | tee docs/evidence/phase-5/5.6-traceability.txt
  grep -Eq '^source_commit=[0-9a-f]{40}$' docs/evidence/phase-5/5.6-traceability.txt
  grep -Eq '^ci_run=' docs/evidence/phase-5/5.6-traceability.txt
  grep -Eq '^digest=sha256:[0-9a-f]{64}$' docs/evidence/phase-5/5.6-traceability.txt
  bash scripts/verify-signature.sh "$CURRENT_IMAGE"
  ```
- **Failure/rollback:** If traceability fails, verify `dist/promoted-image.json`/CI metadata and the deployed digest; fix the missing link rather than editing evidence by hand. If Dependabot YAML is invalid, fix and push. Rollback by reverting the config commit; no cluster changes.
- **Doc updates:** `docs/CI.md` (traceability table + Dependabot coverage), `docs/evidence/README.md` (phase 5), `CHANGELOG.md`.

### 5.7 Phase 5 gate, verification script, and tag

- **Goal:** Verify supply-chain exit criteria, encode them, capture evidence, and tag `phase-5-baseline`.
- **Prerequisites:** Steps 5.1–5.6 verified; deployed image comes from GHCR and is signed.
- **Primary artifacts:** `scripts/verify-phase-5.sh` (actionlint, no-latest, branch protection, CI success, deployed digest signature, traceability evidence, Dependabot config, Trivy local scan), evidence `5.7-phase-5-verify.txt`, tag `phase-5-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-5.sh
  bash scripts/verify-phase-5.sh 2>&1 | tee docs/evidence/phase-5/5.7-phase-5-verify.txt
  bash scripts/check-no-latest.sh
  bash scripts/verify-signature.sh "$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}')"
  git diff --check
  test -z "$(git status --porcelain)"
  if ! git rev-parse -q --verify "refs/tags/phase-5-baseline" >/dev/null; then git tag -a phase-5-baseline -m "Phase 5 baseline"; fi
  test "$(git rev-list -n 1 phase-5-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix failed checks and re-run; do not tag with failing gates or a dirty tree. If the violation PR evidence is missing, repeat 5.5 and close the PR again. Remove only the local tag if it points at the wrong commit. No cluster deletion.
- **Doc updates:** `README.md` (Phase 5 status/supply chain), `ROADMAP.md`, `docs/CI.md` (final), `docs/evidence/README.md`, `CHANGELOG.md`.

## Phase 6 — Infrastructure as Code

**Goal:** make the cluster and its namespaces reproducible from code, with an explicit state and destroy/recreate procedure.
**Exit criteria:** the target environment provisions from documented code; a controlled destroy/recreate succeeds; documented bootstrap + GitOps reconciles the workload with no undocumented manual steps.
**Prerequisites:** Phase 4 gate passed; **Phase 5 not required** (Phase 6 depends on 4, not 5); sealed-secrets key backup exists; `tofu` CLI installed in Step 6.1.
**Out of scope:** cloud/VPS provisioning, remote state backends, multi-cluster, Terraform Cloud. **Stretch:** remote state backend, VPS/k3s module.

### 6.1 OpenTofu bootstrap, layout, and local state decision

- **Goal:** Install pinned OpenTofu, create the `infra/` layout, document local state/backup/guardrails, and ensure state files are gitignored.
- **Prerequisites:** Phase 4 verified; internet access for provider download; `git check-ignore` available.
- **Primary artifacts:** pinned `tofu` in `scripts/versions.env`/`docs/TOOLS.md`, `infra/README.md`, `infra/envs/local/versions.tf`, `scripts/backup-iac-state.sh`, `docs/IAC.md` (state, backup, destroy guards), `.gitignore` entries for OpenTofu state/plans if missing.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  tofu version
  tofu fmt -check -recursive infra
  test -f infra/envs/local/versions.tf
  git check-ignore -q infra/envs/local/terraform.tfstate
  grep -Eqi 'local state|state backup|tofu destroy' docs/IAC.md
  bash -n scripts/backup-iac-state.sh
  ```
- **Failure/rollback:** If OpenTofu cannot be installed for the host arch, stop and record the blocker; do not substitute Terraform silently (requires ADR update). Never commit state or plan files. Rollback is limited to reverting the added config files; no cluster changes.
- **Doc updates:** `docs/IAC.md` (state backend trade-off, local state limitations, backup), `docs/DECISIONS.md` ADR-0012, `docs/TOOLS.md`, `CHANGELOG.md`.

### 6.2 OpenTofu module for the kind cluster and namespaces

- **Goal:** Write the OpenTofu configuration for the `infraforge` kind cluster (pinned node image/config) and `forge-dev`/`forge-staging`/`forge-prod` namespaces, with pinned providers and validated plan.
- **Prerequisites:** Step 6.1 verified; existing cluster does not need to be touched yet; provider versions chosen from verified releases.
- **Primary artifacts:** `infra/modules/kind-cluster/{main,variables,outputs}.tf`, `infra/modules/namespaces/{main,variables,outputs}.tf` (sets environment labels including `pod-security.kubernetes.io/enforce: restricted` and managed label `infraforge.io/managed: "true"`), `infra/envs/local/main.tf`, `outputs.tf`, `terraform.tfvars.example`, `.terraform.lock.hcl`, `docs/IAC.md` (module inputs/outputs).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  tofu fmt -check -recursive infra
  tofu -chdir=infra/envs/local init -input=false
  tofu -chdir=infra/envs/local validate
  tofu -chdir=infra/envs/local plan -input=false -lock=false -out=/tmp/infraforge-infra.tfplan
  tofu -chdir=infra/envs/local show -json /tmp/infraforge-infra.tfplan \
    | jq -e '[.resource_changes[]?.change.actions[]] | index("create") != null'
  if git status --porcelain infra | grep -q 'terraform.tfstate'; then
    echo "ERROR: terraform state file is not ignored"; exit 1
  fi
  ```
  `infra/envs/local/terraform.tfvars` is optional/local; `terraform.tfvars.example` is committed. Plan may fail if an existing `kind` cluster with the same name is referenced; in that case stop and complete 6.3's pre-destroy/import step rather than applying over an unknown state. If the kind provider cannot express the config, switch to the ADR-0012 documented `null_resource` + kind CLI fallback and update the ADR.
- **Failure/rollback:** No apply yet, so rollback = revert config files and delete `.terraform/` + plan; never delete an existing cluster. If provider lock fails, fix version constraints and re-init; do not disable lock checks. If a new provider is introduced, add ADR update.
- **Doc updates:** `docs/IAC.md` (resources, providers, variables, fallback), `docs/DECISIONS.md` ADR-0012 (confirm provider choice), `docs/ARCHITECTURE.md` (IaC layer), `CHANGELOG.md`.

### 6.3 Destroy/recreate from OpenTofu + bootstrap + GitOps reconcile

- **Goal:** Replace the CLI-created cluster with the OpenTofu-managed cluster, then prove a controlled destroy/recreate restores cluster, platform bootstrap, sealed secret, and GitOps workload.
- **Prerequisites:** Step 6.2 verified; sealed-secrets key backed up and restorable; `scripts/bootstrap.sh` created for ingress-nginx, sealed-secrets, Argo CD, and root app; `GITOPS_REPO_URL`/versions pinned; GHCR package readable by the cluster.
- **Primary artifacts:** `scripts/bootstrap.sh` (installs/updates ingress-nginx, sealed-secrets, Argo CD from pinned values, restores `SEALED_SECRETS_KEY_BACKUP` if provided, applies `gitops/bootstrap/root-app.yaml`), `scripts/destroy.sh` (requires `--yes`, verifies context/cluster name, runs `tofu destroy`), updated `docs/RUNBOOK.md` §5.7, evidence `6.3-recreate.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  # 1. Back up the sealed-secrets key outside Git:
  export SEALED_SECRETS_KEY_BACKUP="${HOME}/infraforge-backups/sealed-secrets-key.yaml"
  mkdir -p "$(dirname "$SEALED_SECRETS_KEY_BACKUP")" && chmod 700 "$(dirname "$SEALED_SECRETS_KEY_BACKUP")"
  kubectl --context kind-infraforge -n sealed-secrets get secret -l sealedsecrets.bitnami.com/sealed-secrets-key -o yaml > "$SEALED_SECRETS_KEY_BACKUP"
  chmod 600 "$SEALED_SECRETS_KEY_BACKUP"
  # 2. Replace the CLI-created cluster with an OpenTofu-managed one:
  kubectl config current-context | grep -qx kind-infraforge
  bash scripts/cluster-delete.sh --yes
  tofu -chdir=infra/envs/local apply -input=false -auto-approve
  kubectl --context kind-infraforge get nodes
  kubectl --context kind-infraforge get ns forge-dev forge-staging forge-prod
  bash scripts/bootstrap.sh
  # 3. Verify GitOps reconciled workload and sealed secret:
  kubectl --context kind-infraforge -n argocd get applications
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=300s
  kubectl --context kind-infraforge -n forge-dev get secret forge-api-demo >/dev/null
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  # 4. Controlled destroy and recreate from code:
  kubectl config current-context | grep -qx kind-infraforge
  bash scripts/destroy.sh --yes
  if kind get clusters | grep -qx infraforge; then echo "ERROR: cluster still exists after destroy"; exit 1; fi
  tofu -chdir=infra/envs/local apply -input=false -auto-approve
  bash scripts/bootstrap.sh
  kubectl --context kind-infraforge -n argocd get applications
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=300s
  kubectl --context kind-infraforge -n forge-dev get secret forge-api-demo >/dev/null
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  ```
- **Failure/rollback:** If `tofu apply` fails midway, inspect state (`tofu -chdir=infra/envs/local state list`) and logs; do not hand-edit state. If bootstrap fails, fix the script and rerun the failed stage; if the cluster is unusable, `tofu destroy -auto-approve` (after confirming context) and re-apply. Always restore the sealed-secrets key before expecting `forge-api-demo` to decrypt. If GitOps doesn't reconcile, verify `GITOPS_REPO_URL`, root app, and Argo CD repo access. Never leave the key backup inside the repo.
- **Doc updates:** `docs/RUNBOOK.md` §5.7 (full recreate order), `docs/IAC.md` (bootstrap contract, state backup, key restore), `docs/ARCHITECTURE.md` §7 (failure/recovery), `docs/evidence/README.md`, `CHANGELOG.md`.

### 6.4 IaC drift detection and state backup hygiene

- **Goal:** Prove OpenTofu detects drift in a managed resource and repairs it, and verify a permission-restricted offline state backup exists.
- **Prerequisites:** Step 6.3 verified; OpenTofu state tracks namespaces and the namespace resource config defines the managed label `infraforge.io/managed: "true"`; `$HOME/infraforge-backups/` writable.
- **Primary artifacts:** `scripts/backup-iac-state.sh` (copy with `chmod 600`, print SHA-256; never commit), `scripts/test-iac-drift.sh`, `docs/IAC.md` (state backup/restore and drift procedure), evidence `6.4-iac-drift.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash scripts/backup-iac-state.sh
  test -f "$HOME/infraforge-backups/terraform.tfstate"
  test "$(stat -c '%a' "$HOME/infraforge-backups/terraform.tfstate")" = "600"
  kubectl --context kind-infraforge label ns forge-dev infraforge.io/managed=drifted --overwrite
  RC=0
  tofu -chdir=infra/envs/local plan -detailed-exitcode -input=false -lock=false -out=/tmp/infraforge-drift.tfplan > /tmp/infraforge-drift.log 2>&1 || RC=$?
  test "$RC" -eq 2
  tofu -chdir=infra/envs/local apply -input=false -auto-approve /tmp/infraforge-drift.tfplan
  test "$(kubectl --context kind-infraforge get ns forge-dev -o jsonpath='{.metadata.labels.infraforge\.io/managed}')" = "true"
  tofu -chdir=infra/envs/local plan -detailed-exitcode -input=false -lock=false
  bash scripts/test-iac-drift.sh 2>&1 | tee docs/evidence/phase-6/6.4-iac-drift.txt
  ```
- **Failure/rollback:** If `plan -detailed-exitcode` returns 0 instead of 2, the namespace resource or managed label is missing from config/state; inspect `tofu state list` and fix code or the focused test resource, not by hand-reverting the label as recovery. If `apply` fails, inspect the error and state list; restore from `$HOME/infraforge-backups/terraform.tfstate` only if state is corrupted and record the action. Do not run `tofu destroy` in this step.
- **Doc updates:** `docs/IAC.md` (drift and state restore), `docs/RUNBOOK.md` §5.7, `docs/evidence/README.md`, `CHANGELOG.md`.

### 6.5 Phase 6 gate, verification script, and tag

- **Goal:** Verify IaC exit criteria, encode checks, capture evidence, and tag `phase-6-baseline`.
- **Prerequisites:** Steps 6.1–6.4 verified; cluster/namespaces created by OpenTofu; GitOps reconciled.
- **Primary artifacts:** `scripts/verify-phase-6.sh` (fmt/validate, no-change plan, state gitignored/backup exists, namespaces present, Argo CD apps Synced, secret decrypts, recreate evidence exists), evidence `6.5-phase-6-verify.txt`, tag `phase-6-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-6.sh
  bash scripts/verify-phase-6.sh 2>&1 | tee docs/evidence/phase-6/6.5-phase-6-verify.txt
  tofu fmt -check -recursive infra
  tofu -chdir=infra/envs/local validate
  tofu -chdir=infra/envs/local plan -detailed-exitcode -input=false -lock=false
  bash scripts/check-no-latest.sh
  git diff --check
  test -z "$(git status --porcelain)"
  if ! git rev-parse -q --verify "refs/tags/phase-6-baseline" >/dev/null; then git tag -a phase-6-baseline -m "Phase 6 baseline"; fi
  test "$(git rev-list -n 1 phase-6-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix failed checks; if the recreate evidence is missing, repeat 6.3 and recapture. Do not tag with dirty state or unbacked state. Remove only the local tag if it points at the wrong commit. No cluster deletion in the gate.
- **Doc updates:** `README.md` (Phase 6 status/IaC), `ROADMAP.md`, `docs/IAC.md` (final), `docs/evidence/README.md`, `CHANGELOG.md`.

## Phase 7 — Observability and SRE foundations

**Goal:** measure platform and workload behavior, define what healthy means, and make alerts actionable.
**Exit criteria:** Prometheus targets are UP; dashboards show traffic/errors/latency/resources; at least one SLI/SLO and error budget are documented; a deliberate failure fires the expected alert and triggers the runbook action.
**Prerequisites:** Phase 5 and Phase 6 gates passed; metrics-server/HPA-compatible cluster; 6 GB baseline (4 GB constrained profile allowed with reduced retention/resources); `docs/slo.md` created here.
**Out of scope:** Loki/Tempo/OTel tracing (stretch), external paging, long-term retention.

### 7.1 Metrics-server and reduced kube-prometheus-stack

- **Goal:** Install pinned metrics-server and kube-prometheus-stack with capped resources, 3-day Prometheus retention, ephemeral storage, and selectors that accept our ServiceMonitor/PrometheusRule resources.
- **Prerequisites:** Phase 5 and Phase 6 gates passed; Helm; cluster healthy; host memory headroom; `KUBE_PROMETHEUS_STACK_CHART_VERSION`/`METRICS_SERVER_CHART_VERSION` verified and added to `scripts/versions.env`.
- **Primary artifacts:** `platform/observability/metrics-server-values.yaml` (`--kubelet-insecure-tls` for kind, low resources), `platform/observability/kube-prometheus-stack-values.yaml` (retention 3d, reduced requests/limits, `serviceMonitorSelectorNilUsesHelmValues: false`, `podMonitorSelectorNilUsesHelmValues: false`, `ruleSelectorNilUsesHelmValues: false`), `scripts/observability-install.sh`, updated `scripts/bootstrap.sh` (calls observability install), evidence `7.1-install.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/observability-install.sh
  helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
  helm repo add metrics-server https://kubernetes-sigs.github.io/metrics-server/
  helm repo update prometheus-community metrics-server
  helm search repo prometheus-community/kube-prometheus-stack --version "${KUBE_PROMETHEUS_STACK_CHART_VERSION}" | grep -q "${KUBE_PROMETHEUS_STACK_CHART_VERSION}"
  bash scripts/observability-install.sh
  kubectl --context kind-infraforge -n kube-system rollout status deploy/metrics-server --timeout=180s
  kubectl --context kind-infraforge top nodes
  kubectl --context kind-infraforge -n observability wait --for=condition=Ready pod -l app.kubernetes.io/name=prometheus --timeout=300s
  kubectl --context kind-infraforge -n observability get pods,svc
  kubectl --context kind-infraforge get prometheusrule -A | sed -n '1,20p'
  ```
  Rule and ServiceMonitor selector behavior is verified in 7.2/7.4.
- **Failure/rollback:** If Prometheus/Grafana/Alertmanager pods OOM or nodes report MemoryPressure, stop, capture `kubectl --context kind-infraforge top nodes`, `kubectl --context kind-infraforge describe node`, and events; reduce limits/retention, or move to the 4 GB constrained profile. Do not disable scrape/alert checks. Rollback: `helm uninstall kube-prometheus-stack -n observability --kube-context kind-infraforge` and `helm uninstall metrics-server -n kube-system --kube-context kind-infraforge`; leave workload namespaces untouched.
- **Doc updates:** `docs/RUNBOOK.md` §3/§5.4 (access, observability recovery), `docs/DECISIONS.md` ADR-0010 (confirm values), `docs/ARCHITECTURE.md` §6 (resource budget actuals), `docs/TOOLS.md` (chart versions).

### 7.2 ServiceMonitor and target/metric verification

- **Goal:** Add ServiceMonitors for `forge-api` in each environment, ensure Prometheus scrapes them, and verify workload metrics are present.
- **Prerequisites:** Step 7.1 verified; chart templates; Argo CD apps synced; Git push access.
- **Primary artifacts:** `charts/forge-api/templates/servicemonitor.yaml` (selects Service by `app.kubernetes.io/name: forge-api`, port `http`, path `/metrics`, 15s interval), `serviceMonitor.enabled: true` in env values, `scripts/verify-metrics.sh`, evidence `7.2-targets.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  helm lint charts/forge-api
  helm template forge-api charts/forge-api -f charts/forge-api/environments/dev/values.yaml \
    | kubeconform -strict -summary -ignore-missing-schemas
  git add charts/forge-api && git commit -m "feat: add forge-api service monitors" && git push
  # Wait for Argo CD sync (30s reconciliation) and scrape targets:
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n observability get servicemonitor -A 2>/dev/null | grep -q forge-api && break
    sleep 2
  done
  kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-prometheus 19090:9090 >/tmp/prom-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  curl -fsS 'http://localhost:19090/api/v1/targets?state=active' \
    | jq -e '[.data.activeTargets[] | select(.labels.namespace | startswith("forge-")) | .health] as $h | ($h | length) >= 3 and ($h | all(. == "up"))'
  curl -fsS 'http://localhost:19090/api/v1/query?query=forge_api_http_requests_total' \
    | jq -e '.data.result | length >= 1'
  curl -fsS 'http://localhost:19090/api/v1/query?query=forge_api_build_info' \
    | jq -e '.data.result | length >= 1'
  bash scripts/verify-metrics.sh 2>&1 | tee docs/evidence/phase-7/7.2-targets.txt
  ```
- **Failure/rollback:** If targets are missing/down, check ServiceMonitor namespace/labels/port, Service port name `http`, Prometheus selector flags, and ServiceMonitor CRD; fix in chart, commit, push. Roll back the chart commit if needed. Do not loosen Prometheus selectors or disable scrape. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §4 (`PrometheusTargetDown`), `docs/ARCHITECTURE.md` (metrics flow), `docs/evidence/README.md`, `CHANGELOG.md`.

### 7.3 Dashboards as code

- **Goal:** Create golden-signal, cluster-health, and resource dashboards as JSON in Git, deployed by a GitOps Application and loaded by Grafana's sidecar.
- **Prerequisites:** Step 7.2 verified; Grafana pod running; Git push access.
- **Primary artifacts:** `platform/observability/dashboards/{forge-api-golden-signals,kubernetes-health,resource-utilization}.json`, `kustomization.yaml` (configMapGenerator with `grafana_dashboard: "1"` label), `gitops/apps/observability-dashboards.yaml`, `scripts/verify-dashboards.sh`, evidence `7.3-dashboards.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  for f in platform/observability/dashboards/*.json; do jq -e '.title and (.panels | length > 0)' "$f" >/dev/null; done
  kubectl --context kind-infraforge kustomize platform/observability/dashboards \
    | kubeconform -strict -summary -ignore-missing-schemas
  git add platform/observability/dashboards gitops/apps/observability-dashboards.yaml
  git commit -m "feat: add dashboards as code" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n argocd get application observability-dashboards -o jsonpath='{.status.sync.status}' 2>/dev/null | grep -qx Synced && break
    sleep 2
  done
  kubectl --context kind-infraforge -n argocd get application observability-dashboards -o jsonpath='{.status.sync.status}' | grep -qx Synced
  test "$(kubectl --context kind-infraforge -n observability get configmap -l grafana_dashboard=1 -o jsonpath='{.items | length}')" -ge 3
  GRAFANA_PASS="$(kubectl --context kind-infraforge -n observability get secret kube-prometheus-stack-grafana -o jsonpath='{.data.admin-password}' | base64 -d)"
  kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80 >/tmp/grafana-pf.log 2>&1 &
  GPF_PID=$!
  trap 'kill "$GPF_PID" 2>/dev/null' EXIT
  sleep 3
  curl -fsS -u "admin:${GRAFANA_PASS}" 'http://localhost:3000/api/search?query=Forge' | jq -e 'length >= 1'
  unset GRAFANA_PASS
  bash scripts/verify-dashboards.sh 2>&1 | tee docs/evidence/phase-7/7.3-dashboards.txt
  ```
- **Failure/rollback:** If dashboards are not loaded, check ConfigMap labels (`grafana_dashboard: "1"`), namespace, Grafana sidecar logs, and UID/title JSON validity. Fix JSON and push; revert the commit if the app fails. Never store Grafana admin credentials in Git. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §3 (Grafana access + dashboards), `docs/ARCHITECTURE.md` (observability), `docs/evidence/README.md`, `CHANGELOG.md`.

### 7.4 SLI/SLO definition and recording rules

- **Goal:** Document SLIs/SLOs and error-budget policy in `docs/slo.md`, add Prometheus recording rules, and deploy them via GitOps.
- **Prerequisites:** Step 7.2 verified (metrics present); `promtool` pinned (install in this step and record in `docs/TOOLS.md`); Git push access.
- **Primary artifacts:** `docs/slo.md` (availability SLO 99.0% over 7d, latency SLO 95% of requests < 300ms over 7d, error budget 1%, burn-rate policy, error budget policy, canary criteria), `platform/observability/rules/forge-api-slo.yaml` (groups `forge-api-slo`; recording rules `forge:http_error_ratio:1m`, `forge:http_error_ratio:5m`, `forge:http_error_ratio:1h`, `forge:http_error_budget_burn_rate:{1m,5m,1h}`, `forge:http_latency_p95:1m`, `forge:http_latency_good_ratio:1m`), `platform/observability/rules/kustomization.yaml`, `gitops/apps/observability-rules.yaml`, `scripts/verify-slo-rules.sh`, evidence `7.4-slo-rules.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  promtool --version
  promtool check rules platform/observability/rules/forge-api-slo.yaml
  kubectl --context kind-infraforge kustomize platform/observability/rules \
    | kubeconform -strict -summary -ignore-missing-schemas
  git add docs/slo.md platform/observability/rules gitops/apps/observability-rules.yaml
  git commit -m "feat: define slo rules for forge-api" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n argocd get application observability-rules -o jsonpath='{.status.sync.status}' 2>/dev/null | grep -qx Synced && break
    sleep 2
  done
  kubectl --context kind-infraforge -n argocd get application observability-rules -o jsonpath='{.status.sync.status}' | grep -qx Synced
  kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-prometheus 19090:9090 >/tmp/prom-pf.log 2>&1 &
  PF_PID=$!
  trap 'kill "$PF_PID" 2>/dev/null' EXIT
  sleep 3
  curl -fsS 'http://localhost:19090/api/v1/rules' | jq -e '.data.groups[] | select(.name == "forge-api-slo")'
  curl -fsS 'http://localhost:19090/api/v1/query?query=forge:http_error_ratio:1m' | jq -e '.data.result | length >= 1'
  bash scripts/verify-slo-rules.sh 2>&1 | tee docs/evidence/phase-7/7.4-slo-rules.txt
  ```
- **Failure/rollback:** If rules fail `promtool`, fix PromQL/types and retry. If the rule group is not loaded, check PrometheusRule labels/namespace, Prometheus rule selector flags, and the `observability-rules` Application. Rollback by reverting the commit; do not delete the SLO doc. No cluster deletion.
- **Doc updates:** `docs/slo.md` (final targets, queries, policy), `docs/RUNBOOK.md` §4/§6, `docs/evidence/README.md`, `CHANGELOG.md`.

### 7.5 Alert rules, local Alertmanager route, and runbook validation

- **Goal:** Add error/latency/down/burn-rate alerts, verify Alertmanager sees alerts locally, and run a controlled error injection that fires `ForgeApiHighErrorRate` and is resolved by the runbook action.
- **Prerequisites:** Steps 7.3–7.4 verified; dev values enable `chaos.enabled: true`; staging/prod keep `chaos.enabled: false`; Alertmanager running with local route (default null receiver is acceptable; no external notification).
- **Primary artifacts:** `platform/observability/rules/forge-api-alerts.yaml` (PrometheusRule group `forge-api-alerts`: `ForgeApiDown`, `ForgeApiHighErrorRate`, `ForgeApiHighLatency`, `ForgeApiErrorBudgetFastBurn`), `scripts/test-alert.sh` (targets each dev pod's `/chaos`, drives traffic, waits for firing via Prometheus API, checks Alertmanager `/api/v2/alerts`, performs runbook action `POST /chaos?mode=off`, asserts resolution, writes timing lines), updated `docs/RUNBOOK.md` §4/§5, evidence `7.5-alert-runbook.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  promtool check rules platform/observability/rules/*.yaml
  yq -e '.chaos.enabled == true' charts/forge-api/environments/dev/values.yaml
  yq -e '.chaos.enabled == false' charts/forge-api/environments/prod/values.yaml
  git add platform/observability/rules charts/forge-api/environments
  git commit -m "feat: add forge-api alerts and dev chaos enablement" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n argocd get application observability-rules -o jsonpath='{.status.sync.status}' 2>/dev/null | grep -qx Synced && break
    sleep 2
  done
  bash -n scripts/test-alert.sh
  bash scripts/test-alert.sh --namespace forge-dev --alert ForgeApiHighErrorRate --mode error --duration 300s \
    2>&1 | tee docs/evidence/phase-7/7.5-alert-runbook.txt
  grep -q '^alert_state=firing$' docs/evidence/phase-7/7.5-alert-runbook.txt
  grep -q '^runbook_action=' docs/evidence/phase-7/7.5-alert-runbook.txt
  grep -q '^alert_state=resolved$' docs/evidence/phase-7/7.5-alert-runbook.txt
  ```
  `test-alert.sh` must fail non-zero if the alert does not fire, does not reach Alertmanager, the runbook action does not restore health, or the alert does not resolve.
- **Failure/rollback:** If the alert never fires, check recording rules, `for:` duration, traffic volume, that both dev pods received `/chaos` error mode, and Alertmanager/Prometheus connectivity. If it never resolves, verify `/chaos?mode=off` on each pod and restart pods only after capturing logs; if a pod is stuck, `kubectl --context kind-infraforge -n forge-dev rollout restart deploy/forge-api` and confirm Argo CD syncs. Do not lower alert thresholds just to pass. Rollback: revert the commit and restore dev chaos setting after investigation. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §4/§5 (alert table, action commands), `docs/slo.md` (alert thresholds/burn policy), `docs/evidence/README.md`, `CHANGELOG.md`.

### 7.6 Break → observe → recover evidence with latency injection

- **Goal:** Run a second controlled failure (latency injection), record a timeline with queries/alert/runbook action/MTTR-like duration, and update the runbook with any gaps found.
- **Prerequisites:** Step 7.5 verified; `scripts/test-alert.sh` supports `--mode latency`; `ForgeApiHighLatency` alert exists.
- **Primary artifacts:** evidence `docs/evidence/phase-7/7.6-latency-alert.txt`, `scripts/verify-alert-clean.sh` (asserts no injected fault remains, `/readyz` passes, and alerts are resolved), and `docs/evidence/phase-7/7.6-break-observe-recover.md` (Started, Detected, Mitigated, Verified timestamps, exact queries, alert names, runbook action, observed MTTR, reflection), updated `docs/RUNBOOK.md` if gaps found.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash scripts/test-alert.sh --namespace forge-dev --alert ForgeApiHighLatency --mode latency --duration 300s \
    2>&1 | tee docs/evidence/phase-7/7.6-latency-alert.txt
  grep -q '^alert_state=firing$' docs/evidence/phase-7/7.6-latency-alert.txt
  grep -q '^alert_state=resolved$' docs/evidence/phase-7/7.6-latency-alert.txt
  test -s docs/evidence/phase-7/7.6-break-observe-recover.md
  for key in Started Detected Mitigated Verified MTTR; do
    grep -q "$key" docs/evidence/phase-7/7.6-break-observe-recover.md || { echo "missing section: $key"; exit 1; }
  done
  bash scripts/verify-alert-clean.sh
  ```
- **Failure/rollback:** If latency injection does not exceed the p95 threshold, verify the delay parameter (e.g., 500ms), traffic volume, and metric histogram buckets; fix the script/query and repeat. Always restore `/chaos?mode=off` and confirm `/readyz` returns 2xx and alerts resolve. If system health is uncertain, run the Fast Health Check and restart the dev deployment; record actions. Do not fabricate timestamps. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §4/§5 (lessons), `docs/slo.md` (if threshold/query refined), `docs/evidence/README.md`, `CHANGELOG.md`.

### 7.7 Phase 7 gate, verification script, and tag

- **Goal:** Verify observability/SLO exit criteria, encode checks, capture evidence, and tag `phase-7-baseline`.
- **Prerequisites:** Steps 7.1–7.6 verified; Prometheus targets UP; SLO doc/rules/alerts/dashboards present; alert evidence captured.
- **Primary artifacts:** `scripts/verify-phase-7.sh` (metrics-server ready, Prometheus targets for `forge-*` up, dashboards ConfigMaps >= 3, `forge-api-slo` + `forge-api-alerts` groups loaded, `docs/slo.md` has SLO/error budget, alert evidence firing/resolved, Alertmanager reachable, Argo CD apps Synced, no `latest`), evidence `7.7-phase-7-verify.txt`, tag `phase-7-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-7.sh
  bash scripts/verify-phase-7.sh 2>&1 | tee docs/evidence/phase-7/7.7-phase-7-verify.txt
  bash scripts/check-no-latest.sh
  grep -Eqi 'SLI|SLO' docs/slo.md && grep -Eqi 'error budget' docs/slo.md
  promtool check rules platform/observability/rules/*.yaml
  git diff --check
  test -z "$(git status --porcelain)"
  if ! git rev-parse -q --verify "refs/tags/phase-7-baseline" >/dev/null; then git tag -a phase-7-baseline -m "Phase 7 baseline"; fi
  test "$(git rev-list -n 1 phase-7-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix failed checks; if alert evidence is missing, repeat 7.5/7.6 and restore health before tagging. Do not tag with failing targets, unresolved alerts, or dirty tree. Remove only the local tag if it points at the wrong commit. No cluster deletion.
- **Doc updates:** `README.md` (Phase 7 status/observability), `ROADMAP.md`, `docs/slo.md` (final), `docs/RUNBOOK.md` (final alert table), `docs/ARCHITECTURE.md` (resource actuals), `CHANGELOG.md`.

## Phase 8 — Progressive delivery and automated rollback

**Goal:** release changes gradually and roll back unhealthy releases based on measured error rate and latency.
**Exit criteria:** a healthy canary is promoted to 100%; a deliberately unhealthy release fails analysis and is rolled back automatically; both outcomes are recorded with release/rollback procedures.
**Prerequisites:** Phase 7 gate passed; Prometheus recording rules and alerts healthy; workload/chart support `FORGE_FAILURE_RATE` (default 0) exposed as `failureRate` with the fault semantics defined in 8.2 (affects `GET /` only; health/readiness stay 200; implement and unit-test in 8.2 if not already present); `chaos.enabled` true only in dev/staging; prod keeps `chaos.enabled: false` and `failureRate: 0`.
**Out of scope:** service mesh traffic shifting, feature-flag service, blue/green (canary + rollback is the core).

### 8.1 Install Argo Rollouts and migrate `forge-api` to a Canary Rollout

- **Goal:** Install pinned Argo Rollouts (low-resource, dashboard disabled), add the pinned `kubectl-argo-rollouts` plugin, and replace the workload Deployment with a Rollout in all envs.
- **Prerequisites:** Phase 7 gate; `ARGO_ROLLOUTS_CHART_VERSION` / `KUBECTL_ARGO_ROLLOUTS_VERSION` verified and added to `scripts/versions.env`; Git push access; Argo CD apps Synced.
- **Primary artifacts:** `platform/rollouts/values.yaml`, `scripts/rollouts-install.sh`, updated `scripts/bootstrap.sh` (calls rollouts install), `charts/forge-api/templates/rollout.yaml` (replaces `deployment.yaml`), env values `workload.kind: Rollout` + canary steps, `docs/TOOLS.md` update, evidence `8.1-rollouts.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  helm repo add argo https://argoproj.github.io/argo-helm
  helm repo update argo
  helm search repo argo/argo-rollouts --version "${ARGO_ROLLOUTS_CHART_VERSION}" | grep -q "${ARGO_ROLLOUTS_CHART_VERSION}"
  bash scripts/rollouts-install.sh
  kubectl --context kind-infraforge -n argo-rollouts wait --for=condition=available deploy --all --timeout=180s
  kubectl argo rollouts version
  helm lint charts/forge-api
  for env in dev staging prod; do
    helm template forge-api charts/forge-api -f "charts/forge-api/environments/${env}/values.yaml" \
      | kubeconform -strict -summary -ignore-missing-schemas
  done
  git add platform/rollouts scripts/rollouts-install.sh scripts/bootstrap.sh scripts/versions.env charts/forge-api docs/TOOLS.md
  git commit -m "feat: install argo rollouts and migrate forge-api to rollout" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n forge-dev get rollout forge-api >/dev/null 2>&1 && break
    sleep 2
  done
  kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 5m
  if kubectl --context kind-infraforge -n forge-dev get deploy forge-api >/dev/null 2>&1; then
    echo "ERROR: legacy Deployment forge-api still exists"; exit 1
  fi
  kubectl argo rollouts --context kind-infraforge -n forge-dev get rollout forge-api
  ```
- **Failure/rollback:** If the Rollout controller is not ready, inspect `helm status`, events, and resources; if old Deployment pods remain and affect canary traffic, delete only the legacy Deployment after the Rollout is healthy and record it as a migration action. Rollback: revert the chart commit to restore Deployment, let Argo CD sync, and uninstall Rollouts only if it blocks reconciliation. Do not change canary thresholds to hide failures. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §5.2 (rollout commands), `docs/ARCHITECTURE.md` (progressive delivery layer), `docs/DECISIONS.md` ADR-0011 (confirm), `docs/TOOLS.md`, `CHANGELOG.md`.

### 8.2 AnalysisTemplates for error rate and p95 latency

- **Goal:** Add Prometheus-backed AnalysisTemplates that fail closed on missing data, wire them into the Rollout canary strategy, and verify they render/reference correctly.
- **Prerequisites:** Step 8.1 verified; metrics and recording rules from Phase 7 present; workload/chart support `failureRate`/`FORGE_FAILURE_RATE` with unit tests (add if missing).
- **Primary artifacts:** `charts/forge-api/templates/analysistemplate.yaml` (`forge-api-error-rate`, `forge-api-latency`), Rollout canary `analysis` config referencing both templates, `charts/forge-api/templates/rollout.yaml` (env `FORGE_FAILURE_RATE` from `.Values.failureRate`), `scripts/verify-analysis.sh`, evidence `8.2-analysis.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  (cd workloads/forge-api && go test ./...)
  helm lint charts/forge-api
  helm template forge-api charts/forge-api -f charts/forge-api/environments/dev/values.yaml \
    | kubeconform -strict -summary -ignore-missing-schemas
  helm template forge-api charts/forge-api -f charts/forge-api/environments/dev/values.yaml \
    | yq -e 'select(.kind == "AnalysisTemplate") | .metadata.name' | grep -qx 'forge-api-error-rate'
  git add workloads/forge-api charts/forge-api && git commit -m "feat: add prometheus analysis templates for canary" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n forge-dev get analysistemplate forge-api-error-rate >/dev/null 2>&1 && break
    sleep 2
  done
  kubectl --context kind-infraforge -n forge-dev get analysistemplate
  kubectl --context kind-infraforge -n forge-dev get rollout forge-api \
    -o jsonpath='{.spec.strategy.canary.analysis.templates[*].templateName}' | grep -q 'forge-api-error-rate'
  bash scripts/verify-analysis.sh 2>&1 | tee docs/evidence/phase-8/8.2-analysis.txt
  ```
  Template design requirements: queries are scoped to the release namespace; error-rate success requires `len(result) > 0` and ratio `< 0.05`; latency success requires `len(result) > 0` and p95 `< 0.3`; short interval/count so a healthy canary completes in a few minutes and a 100% failing canary aborts quickly.
  `FORGE_FAILURE_RATE` semantics (final): value `0.0`–`1.0` (default `0`) returns HTTP 500 for that fraction of `GET /` requests (`1.0` fails every `GET /`); `/healthz`, `/readyz`, `/version`, `/metrics`, and `/chaos` are never faulted, so pods remain Ready during canary analysis. Unit tests cover `0`, a fractional value, `1.0`, and `/healthz` + `/readyz` returning 200 at `1.0`; canary traffic and the error-rate AnalysisTemplate target `GET /` business requests.
- **Failure/rollback:** If an AnalysisTemplate is missing or not referenced, inspect Helm render and Argo CD sync status. If queries fail/no data, verify metric names/labels and ServiceMonitor targets; do not loosen success conditions to accept missing data. Roll back the commit if the Rollout cannot start. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §5.2, `docs/slo.md` (canary analysis thresholds/queries), `docs/GITOPS.md` (rollout strategy), `README.md` (workload contract note for `FORGE_FAILURE_RATE` test fault semantics), `docs/evidence/README.md`, `CHANGELOG.md`.

### 8.3 Healthy canary promotion to 100%

- **Goal:** Promote a healthy release through the canary steps, verify analysis runs pass, and reach 100% stable with observable new version.
- **Prerequisites:** Step 8.2 verified; dev `failureRate: 0`; Argo Rollouts plugin working; `kubectl argo rollouts` version matches cluster; traffic generator or curl loop available against `forge.local`.
- **Primary artifacts:** `scripts/test-healthy-canary.sh` (triggers a new digest in dev via promotion or chart annotation, drives steady traffic with `curl`, watches rollout, writes step/analysis/promotion timeline), updated `charts/forge-api/environments/dev/values.yaml` (`failureRate: 0`), evidence `docs/evidence/phase-8/8.3-healthy-rollout.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubectl --context kind-infraforge -n forge-dev get rollout forge-api -o jsonpath='{.spec.strategy.canary.steps}' | jq -e 'length >= 2'
  yq -e '.failureRate == 0' charts/forge-api/environments/dev/values.yaml
  # Start background traffic during the rollout (bash loop; stops when script exits):
  (for i in $(seq 1 120); do curl -fsS -H 'Host: forge.local' http://localhost/ >/dev/null 2>&1; sleep 1; done) &
  TRAFFIC_PID=$!
  trap 'kill "$TRAFFIC_PID" 2>/dev/null' EXIT
  bash scripts/test-healthy-canary.sh --namespace forge-dev \
    2>&1 | tee docs/evidence/phase-8/8.3-healthy-rollout.txt
  grep -q '^rollout_result=promoted$' docs/evidence/phase-8/8.3-healthy-rollout.txt
  if grep -q '^analysis_phase=failed$' docs/evidence/phase-8/8.3-healthy-rollout.txt; then
    echo "ERROR: unexpected failed analysis during healthy rollout"; exit 1
  fi
  kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 5m
  kubectl argo rollouts --context kind-infraforge -n forge-dev get rollout forge-api
  curl -fsS -H 'Host: forge.local' http://localhost/version
  ```
  `test-healthy-canary.sh` must: (1) ensure a new ReplicaSet/image digest is introduced without changing desired semantics (e.g., a version label bump or `kubectl argo rollouts promote` after a fresh digest promotion via the Phase 5 script), (2) start traffic, (3) wait for the rollout to become `Healthy` at 100%, (4) fail if any AnalysisRun fails or if the rollout exceeds timeout.
- **Failure/rollback:** If analysis fails on a healthy candidate, inspect `kubectl --context kind-infraforge -n forge-dev get analysisrun` and Prometheus queries (are targets up? is traffic present? metric labels correct?) and fix the template, not the pass condition. If rollout stalls, `kubectl argo rollouts --context kind-infraforge -n forge-dev get rollout forge-api --watch`; abort with `kubectl argo rollouts --context kind-infraforge -n forge-dev abort forge-api` if needed, then undo the test change via `git revert` and let Argo CD sync. Never leave a stuck rollout; no cluster deletion.
- **Doc updates:** `docs/GITOPS.md` (rollout procedure, expected timeline), `docs/RUNBOOK.md` §5.2, `docs/evidence/README.md`, `CHANGELOG.md`.

### 8.4 Unhealthy canary automatic rollback

- **Goal:** Introduce a failing candidate (high error rate) in dev, prove canary analysis fails, the Rollout aborts/rolls back automatically, and 100% traffic returns to the previous healthy version.
- **Prerequisites:** Step 8.3 verified; dev `failureRate` can be set via Git; fault semantics from 8.2: `failureRate: 1.0` makes every `GET /` request return HTTP 500 while `/healthz`, `/readyz`, `/version`, and `/metrics` keep succeeding so pods stay Ready during analysis; `test-unhealthy-canary.sh` drives traffic to `/` and restores `failureRate: 0` via a pushed revert commit.
- **Primary artifacts:** `scripts/test-unhealthy-canary.sh` (after the merged `failureRate: 1.0` change syncs via Argo CD, drives traffic to `/`, asserts AnalysisRun `Failed` and Rollout `Degraded`/`Aborted`, asserts stable ReplicaSet serves, then reverts the test merge on `main`, pushes, and waits for a Healthy rollout), evidence `docs/evidence/phase-8/8.4-unhealthy-rollback.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  git checkout -b test/unhealthy-canary
  yq -i '.failureRate = 1.0' charts/forge-api/environments/dev/values.yaml
  git add charts/forge-api/environments/dev/values.yaml
  git commit -m "test: unhealthy canary fault injection"
  git push -u origin test/unhealthy-canary
  git checkout main
  PR_URL="$(gh pr create --repo "$GITHUB_REPOSITORY" --title "test: unhealthy canary (do not merge)" --body "Verifies automatic rollback." --base main --head test/unhealthy-canary)"
  gh pr checks "$PR_URL" --repo "$GITHUB_REPOSITORY" --watch
  # Merge temporarily so Argo CD can sync; the script reverts it after the test:
  gh pr merge "$PR_URL" --repo "$GITHUB_REPOSITORY" --squash --delete-branch
  git pull --ff-only
  bash scripts/test-unhealthy-canary.sh --namespace forge-dev \
    2>&1 | tee docs/evidence/phase-8/8.4-unhealthy-rollback.txt
  grep -q '^analysis_result=failed$' docs/evidence/phase-8/8.4-unhealthy-rollback.txt
  grep -q '^rollout_result=aborted$' docs/evidence/phase-8/8.4-unhealthy-rollback.txt
  grep -q '^served_by_stable=true$' docs/evidence/phase-8/8.4-unhealthy-rollback.txt
  test "$(yq -r '.failureRate' charts/forge-api/environments/dev/values.yaml)" = "0"
  kubectl argo rollouts --context kind-infraforge -n forge-dev get rollout forge-api
  kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 5m
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  ```
  `test-unhealthy-canary.sh` must assert (a) an AnalysisRun exists with `phase: Failed`, (b) Rollout status is `Degraded` or has `abort`/`rollback` transition with stable ReplicaSet at full replicas, (c) traffic served only by the stable revision during the failure window, and (d) after pushing a revert commit back to `failureRate: 0`, a normal rollout reaches `Healthy`. It must not tolerate a passing AnalysisRun for the broken candidate.
- **Failure/rollback:** If the bad release was promoted to 100%, immediately `kubectl argo rollouts --context kind-infraforge -n forge-dev abort forge-api` and/or `undo`, then revert the Git commit and let Argo CD sync; capture evidence of the failure. Fix the AnalysisTemplate, not the test success condition. Never leave `failureRate: 1.0` on `main` or in any values file. If the test commit was merged without intended revert, `git revert` the merge commit and push. No cluster deletion.
- **Doc updates:** `docs/RUNBOOK.md` §5.2 (rollback procedure, abort/undo, verification), `docs/slo.md` (canary failure behavior), `docs/GITOPS.md`, `docs/evidence/README.md`, `CHANGELOG.md`.

### 8.5 Phase 8 gate, verification script, and tag

- **Goal:** Verify progressive-delivery exit criteria, encode checks, capture evidence, and tag `phase-8-baseline`.
- **Prerequisites:** Steps 8.1–8.4 verified; dev healthy at `failureRate: 0`; evidence files for healthy promotion and automatic rollback exist.
- **Primary artifacts:** `scripts/verify-phase-8.sh` (Argo Rollouts ready, Rollout CRDs, no legacy Deployment in forge-* namespaces, AnalysisTemplates present, Rollout Healthy, healthy + unhealthy evidence files present and contain required markers, no `latest`, prod `chaos.enabled: false` and `failureRate: 0`), evidence `docs/evidence/phase-8/8.5-phase-8-verify.txt`, tag `phase-8-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-8.sh
  bash scripts/verify-phase-8.sh 2>&1 | tee docs/evidence/phase-8/8.5-phase-8-verify.txt
  bash scripts/check-no-latest.sh
  yq -e '.chaos.enabled == false and .failureRate == 0' charts/forge-api/environments/prod/values.yaml
  kubectl --context kind-infraforge -n forge-dev get rollout forge-api -o jsonpath='{.status.phase}' | grep -qx Healthy
  for ns in forge-dev forge-staging forge-prod; do
    if kubectl --context kind-infraforge -n "$ns" get deploy forge-api >/dev/null 2>&1; then
      echo "ERROR: legacy Deployment forge-api still exists in $ns"; exit 1
    fi
  done
  git diff --check
  test -z "$(git status --porcelain)"
  if ! git rev-parse -q --verify "refs/tags/phase-8-baseline" >/dev/null; then git tag -a phase-8-baseline -m "Phase 8 baseline"; fi
  test "$(git rev-list -n 1 phase-8-baseline)" = "$(git rev-parse HEAD)"
  ```
  In `verify-phase-8.sh`, assert the absence of a Deployment using `kubectl --context kind-infraforge -n "$ns" get deploy -o name` and fail if the output is non-empty; never weaken the assertion.
- **Failure/rollback:** Fix any failing rollout/analysis before tagging; if rollout is degraded, abort/undo and restore Git before rerunning. Do not tag with an unhealthy rollout or missing rollback evidence. Remove only the local tag if wrong. No cluster deletion.
- **Doc updates:** `README.md` (Phase 8 status/progressive delivery), `ROADMAP.md`, `docs/GITOPS.md` (final), `docs/evidence/README.md`, `CHANGELOG.md`.

## Phase 9 — Reliability, backup/restore, and incident learning

**Goal:** validate recovery assumptions with measured RPO/RTO, practice backup/restore and failure injection, test load-based scaling, and convert an incident simulation into a postmortem with implemented actions.
**Exit criteria:** documented RPO/RTO and backup scope; a backup/restore drill restores isolated demo data with a measured duration and checksum; at least two native chaos experiments recover within target; a k6 load test drives HPA scale-out and back; a dated postmortem records MTTR and at least one implemented, verified action item.
**Prerequisites:** Phase 8 gate passed; namespace `data-demo` approved; `k6` pinned (installed in 9.5); 6 GB baseline (4 GB constrained profile documented in ADR-0002).
**Out of scope / stretch:** Velero, Chaos Mesh, external backup store, Litmus, database operators. Stretch evaluation is recorded in 9.7 and is not required for the gate.

### 9.1 RPO/RTO targets and reliability scope

- **Goal:** Define what data is backed up, where backups live, the target RPO/RTO for the demo dataset and cluster bootstrap, and the allowed downtime for failure experiments.
- **Prerequisites:** Phase 8 gate; ADR-0013 (reliability/backup) and ADR-0014/0002 resource constraints reviewed.
- **Primary artifacts:** `docs/RELIABILITY.md` (data inventory, RPO/RTO table, backup location outside Git, retention, restore steps, constraints, removal of demo namespace procedure), updates to `docs/DECISIONS.md` ADR-0013 if targets change, update to `docs/RUNBOOK.md` §4/§5.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  test -s docs/RELIABILITY.md
  grep -Eqi 'RPO' docs/RELIABILITY.md && grep -Eqi 'RTO' docs/RELIABILITY.md
  grep -Eqi 'backup' docs/RELIABILITY.md && grep -Eqi 'restore' docs/RELIABILITY.md
  grep -Eqi 'data-demo' docs/RELIABILITY.md
  git diff --check
  ```
- **Failure/rollback:** Documentation-only; if targets are unrealistic for a single-node kind host (e.g., RPO 0), reduce them explicitly and record the accepted data loss rather than claiming zero. Rollback = revert the doc commit. No cluster change.
- **Doc updates:** `docs/RELIABILITY.md` (created), `docs/RUNBOOK.md` §5, `CHANGELOG.md`.

### 9.2 Isolated `data-demo` persistent workload

- **Goal:** Create namespace `data-demo` with a small PVC-backed demo workload served by GitOps, keeping `forge-api` stateless and `forge-*` namespaces unaffected.
- **Prerequisites:** Step 9.1 verified; Argo CD self-heal active; storage class `standard` (kind local-path) available; pinned image digest for a small utility image (verified exists) and recorded in `scripts/versions.env` or values; namespace label for Pod Security `restricted` (pod must meet restricted profile or documented exception — prefer restricted-compatible image).
- **Primary artifacts:** `gitops/apps/data-demo.yaml` (sync-wave after root; namespace `data-demo` created by bootstrap or separate app), `platform/data-demo/namespace.yaml` (Pod Security labels), `platform/data-demo/pvc.yaml` (1Gi), `platform/data-demo/deployment.yaml` (single replica, non-root, readOnlyRootFilesystem with emptyDir for temp, volume mounted at `/data`, pinned digest, requests `25m/32Mi`, limits `100m/128Mi`), `platform/data-demo/kustomization.yaml`, `scripts/test-data-demo.sh`, evidence `docs/evidence/phase-9/9.2-data-demo.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  kubectl --context kind-infraforge kustomize platform/data-demo \
    | kubeconform -strict -summary -ignore-missing-schemas
  bash scripts/check-no-latest.sh
  grep -R "image:.*@" platform/data-demo/deployment.yaml
  git add platform/data-demo gitops/apps/data-demo.yaml
  git commit -m "feat: add isolated data-demo pvc workload" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n data-demo get pvc data-demo >/dev/null 2>&1 && break
    sleep 2
  done
  kubectl --context kind-infraforge -n data-demo wait --for=jsonpath='{.status.phase}'=Bound pvc/data-demo --timeout=120s
  kubectl --context kind-infraforge -n data-demo rollout status deploy/data-demo --timeout=180s
  kubectl --context kind-infraforge -n data-demo get pod -l app.kubernetes.io/name=data-demo -o jsonpath='{.items[0].status.containerStatuses[0].ready}' | grep -qx true
  if kubectl --context kind-infraforge -n forge-dev get deploy -o jsonpath='{range .items[*]}{range .spec.template.spec.volumes[*]}{.persistentVolumeClaim.claimName}{"\n"}{end}{end}' | grep -q .; then
    echo "ERROR: forge-dev deployment mounts a PVC"; exit 1
  fi
  bash scripts/test-data-demo.sh 2>&1 | tee docs/evidence/phase-9/9.2-data-demo.txt
  ```
- **Failure/rollback:** If PVC stays Pending, inspect `kubectl --context kind-infraforge -n data-demo describe pvc data-demo` and the kind local-path provisioner; do not switch `forge-api` to stateful. If Pod Security blocks the pod, fix the securityContext rather than weakening the namespace label. Rollback: remove `gitops/apps/data-demo.yaml` and `platform/data-demo/` via Git; delete the `data-demo` namespace only after confirming context (`kubectl config current-context` prints `kind-infraforge`) and record it.
- **Doc updates:** `docs/ARCHITECTURE.md` §4 (isolated state), `docs/RELIABILITY.md` (data inventory), `docs/RUNBOOK.md` §5.5 (data-demo lifecycle), `CHANGELOG.md`.

### 9.3 Backup, simulated loss, and restore drill with measured RPO/RTO

- **Goal:** Back up the demo PVC data to an archive outside Git, inject the backup contents into a fresh PVC, prove checksums match after restore, and record measured restore time (RTO) and data freshness (RPO).
- **Prerequisites:** Step 9.2 verified; `tar`, `sha256sum`, `kubectl --context kind-infraforge cp`/exec available; backup directory `$HOME/infraforge-backups/data-demo/` writable, `chmod 700`.
- **Primary artifacts:** `scripts/backup-data-demo.sh` (writes timestamped tar + sha256 + manifest with backup time), `scripts/restore-data-demo.sh` (requires `--yes`, verifies archive checksum, restores to `data-demo` PVC, prints restore duration), `docs/RELIABILITY.md` (backup/restore procedure, retention, RPO/RTO), evidence `docs/evidence/phase-9/9.3-backup-restore.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/backup-data-demo.sh
  bash -n scripts/restore-data-demo.sh
  # Seed known data inside the pod:
  kubectl --context kind-infraforge -n data-demo exec deploy/data-demo -- sh -c \
    'printf "infraforge-backup-test\n" > /data/seed.txt && sha256sum /data/seed.txt > /data/seed.sha256'
  SEED_SUM="$(kubectl --context kind-infraforge -n data-demo exec deploy/data-demo -- sha256sum /data/seed.txt | awk '{print $1}')"
  # Backup:
  bash scripts/backup-data-demo.sh 2>&1 | tee docs/evidence/phase-9/9.3-backup-restore.txt
  BACKUP_TAR="$(ls -1t "$HOME/infraforge-backups/data-demo"/data-demo-*.tar.gz | sed -n '1p')"
  sha256sum -c "${BACKUP_TAR}.sha256"
  # Simulate loss (remove seed inside PVC) and restore:
  kubectl --context kind-infraforge -n data-demo exec deploy/data-demo -- rm -f /data/seed.txt /data/seed.sha256
  bash scripts/restore-data-demo.sh --yes --archive "$BACKUP_TAR" 2>&1 | tee -a docs/evidence/phase-9/9.3-backup-restore.txt
  RESTORED_SUM="$(kubectl --context kind-infraforge -n data-demo exec deploy/data-demo -- sha256sum /data/seed.txt | awk '{print $1}')"
  test "$RESTORED_SUM" = "$SEED_SUM"
  grep -Eq '^backup_sha256=[0-9a-f]{64}$' docs/evidence/phase-9/9.3-backup-restore.txt
  grep -Eq '^restore_seconds=[0-9]+$' docs/evidence/phase-9/9.3-backup-restore.txt
  grep -Eq '^rpo_seconds=[0-9]+$' docs/evidence/phase-9/9.3-backup-restore.txt
  ```
- **Failure/rollback:** If checksum mismatch or restore fails, stop, keep the archive, inspect `tar -tzf`, file permissions (`data-demo` pod runs non-root; restore must preserve/fix ownership), and `kubectl --context kind-infraforge -n data-demo logs`; do not hand-edit evidence. Do not delete the only archive. Rollback: re-seed data-demo and repeat. Do not touch `forge-*` data. If the restore script needs to scale down/up the demo deployment, do so only in `data-demo`.
- **Doc updates:** `docs/RELIABILITY.md` (measured RPO/RTO, restore procedure), `docs/RUNBOOK.md` §5.5 (data restore), `docs/evidence/README.md`, `CHANGELOG.md`.

### 9.4 Native chaos experiments and recovery evidence

- **Goal:** Run at least two native-chaos experiments against `forge-api` dev (pod deletion under load; readiness failure via `/chaos` fault) and record detection, recovery time, and user impact.
- **Prerequisites:** Steps 9.1–9.3 verified; dev `chaos.enabled: true`, staging/prod false; dev replicas >= 2; traffic loop and `/metrics` available; no Chaos Mesh installed.
- **Primary artifacts:** `scripts/chaos-pod-kill.sh` (streams steady requests, deletes one `forge-api` pod, asserts recovery to Ready and records any failed requests), `scripts/chaos-readiness.sh` (sets readiness fault via `/chaos` if supported/implemented or uses latency/error mode and verifies Service endpoints drop/add and alert/rollout behavior), evidence `docs/evidence/phase-9/9.4-chaos.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  if kubectl --context kind-infraforge -n forge-dev get rollout forge-api >/dev/null 2>&1; then
    MIN_REPLICAS="$(kubectl --context kind-infraforge -n forge-dev get rollout forge-api -o jsonpath='{.spec.replicas}')"
  else
    MIN_REPLICAS="$(kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.replicas}')"
  fi
  test "$MIN_REPLICAS" -ge 2
  bash -n scripts/chaos-pod-kill.sh
  bash -n scripts/chaos-readiness.sh
  bash scripts/chaos-pod-kill.sh --namespace forge-dev 2>&1 | tee docs/evidence/phase-9/9.4-chaos.txt
  grep -q '^experiment=pod-kill$' docs/evidence/phase-9/9.4-chaos.txt
  grep -q '^recovered=true$' docs/evidence/phase-9/9.4-chaos.txt
  grep -q '^failed_requests=0$' docs/evidence/phase-9/9.4-chaos.txt
  bash scripts/chaos-readiness.sh --namespace forge-dev 2>&1 | tee -a docs/evidence/phase-9/9.4-chaos.txt
  grep -q '^experiment=readiness-fault$' docs/evidence/phase-9/9.4-chaos.txt
  grep -q '^recovered=true$' docs/evidence/phase-9/9.4-chaos.txt
  kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 5m
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  # Ensure fault injection is cleared:
  kubectl --context kind-infraforge -n forge-dev get rollout forge-api -o jsonpath='{.status.phase}' | grep -qx Healthy
  ```
  `chaos-pod-kill.sh` must fail if zero requests were sent, if any 5xx responses occurred, if the deleted pod is not replaced, or if recovery exceeds the configured timeout; `chaos-readiness.sh` must clear its fault in a trapped cleanup and fail if it cannot clear it. If `forge-api` does not implement a readiness fault mode, implement it explicitly in the workload with unit tests before this step and document it; do not fake readiness failure by deleting pods. On a single-node cluster, do not inject node-level chaos.
- **Failure/rollback:** If pods do not recover, inspect `kubectl --context kind-infraforge -n forge-dev describe pod`, events, rollout status, and resource pressure (`kubectl --context kind-infraforge top nodes`); if OOMKilled, stop and record evidence before reducing limits in Git. Always clear fault injection via `/chaos?mode=off` (or documented reset) and wait for Healthy. If user impact occurs, follow the alert runbook and record it; do not hide failed requests. Rollback: revert any temporary test values via `git revert`; no namespace deletion.
- **Doc updates:** `docs/RUNBOOK.md` §4/§5 (chaos reset, pod recovery), `docs/RELIABILITY.md` (experiment results, recovery time), `docs/evidence/README.md`, `CHANGELOG.md`.

### 9.5 Load test with k6 and HPA scale-out/scale-in

- **Goal:** Run a deterministic k6 load test against dev while an HPA (v2) monitors CPU, verify scale-up under load and scale-down after, and record latency/error thresholds.
- **Prerequisites:** Step 9.4 verified; metrics-server installed (Phase 7); pinned `k6` binary installed and recorded; `charts/forge-api/templates/hpa.yaml` added (kind `HorizontalPodAutoscaler`, apiVersion `autoscaling/v2`, minReplicas 2, maxReplicas 4 for dev, target CPU utilization 60%, seed requests 50m CPU so HPA can calculate utilization); rollout/Deployment name matches scaleTargetRef; `kubeconform` schema supports `autoscaling/v2`.
- **Primary artifacts:** `load/k6/forge-api-smoke.js` (constant-arrival-rate, thresholds `http_req_failed<0.01`, `http_req_duration{p(95)<500}`), `scripts/load-test.sh` (runs k6 with pinned binary, polls HPA status, asserts scale-out occurred, waits for scale-in, writes metrics), updated chart HPA template + env values (`autoscaling.enabled`, min/max), evidence `docs/evidence/phase-9/9.5-load-hpa.txt`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  k6 version
  helm lint charts/forge-api
  for env in dev staging prod; do
    helm template forge-api charts/forge-api -f "charts/forge-api/environments/${env}/values.yaml" \
      | kubeconform -strict -summary -ignore-missing-schemas
  done
  yq -e '.autoscaling.enabled == true' charts/forge-api/environments/dev/values.yaml
  yq -e '.autoscaling.enabled == false' charts/forge-api/environments/prod/values.yaml
  git add load scripts/load-test.sh charts/forge-api docs/TOOLS.md
  git commit -m "feat: add k6 load test and forge-api hpa" && git push
  for i in $(seq 1 60); do
    kubectl --context kind-infraforge -n forge-dev get hpa forge-api >/dev/null 2>&1 && break
    sleep 2
  done
  kubectl --context kind-infraforge -n forge-dev get hpa forge-api
  bash scripts/load-test.sh --namespace forge-dev --k6-script load/k6/forge-api-smoke.js \
    2>&1 | tee docs/evidence/phase-9/9.5-load-hpa.txt
  grep -q '^hpa_scale_up_observed=true$' docs/evidence/phase-9/9.5-load-hpa.txt
  grep -q '^hpa_scale_down_observed=true$' docs/evidence/phase-9/9.5-load-hpa.txt
  grep -q '^k6_thresholds_passed=true$' docs/evidence/phase-9/9.5-load-hpa.txt
  kubectl --context kind-infraforge -n forge-dev get hpa forge-api
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  ```
  `load-test.sh` must fail if thresholds fail, if HPA does not scale above minReplicas during the load window, if it does not return to min after the cool-down window, or if `metrics-server` has no metrics (`kubectl --context kind-infraforge top pods -A`). If the 4 GB profile cannot scale to 4 replicas, lower `maxReplicas` to 3 in the constrained profile and record it in ADR-0002; do not skip the scale assertion.
- **Failure/rollback:** If HPA shows `<unknown>` targets, check metrics-server, pod requests, and rollout scale subresource; fix requests/labels rather than editing live HPA. If load test destabilizes the node (MemoryPressure, OOM), stop k6 immediately, capture `kubectl --context kind-infraforge top nodes` and events, then reduce k6 VUs/duration or HPA max via Git and re-run. Rollback the chart commit if HPA misbehaves; Argo CD restores baseline. No cluster deletion.
- **Doc updates:** `docs/RELIABILITY.md` (load profile, observed scaling, limits), `docs/RUNBOOK.md` §4/§5.6 (HPA troubleshooting), `docs/TOOLS.md` (`k6` version), `docs/evidence/README.md`, `CHANGELOG.md`.

### 9.6 Incident simulation, postmortem, and implemented action item

- **Goal:** Run one realistic incident simulation (e.g., bad image digest/config causing failing readiness or a latency fault that triggers alerts), follow the runbook to mitigate, then write a dated postmortem with measured MTTR and implement at least one verified preventive/detective action.
- **Prerequisites:** Steps 9.1–9.5 verified; alerting and runbooks active; Git remote write access; postmortem template available; no real secrets in artifacts.
- **Primary artifacts:** dated `docs/POSTMORTEMS/YYYY-MM-DD-<incident>.md` filled from `docs/POSTMORTEMS/TEMPLATE.md` (impact, timeline with UTC timestamps, MTTR, root cause, what went well/poorly, action items with owners/status), evidence `docs/evidence/phase-9/9.6-incident.txt` (detection/alert/mitigation timings, no secrets), at least one implemented action item (e.g., alert `for:` tuning or runbook command or dashboard panel) as a commit with verification evidence.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  POSTMORTEM="$(ls -1 docs/POSTMORTEMS/20*.md | sort | tail -n 1)"
  test -n "$POSTMORTEM" && test -s "$POSTMORTEM"
  for key in Summary Impact Timeline MTTR 'Root cause' 'Action items'; do
    grep -Eqi "^## .*$key" "$POSTMORTEM" || { echo "missing section: $key"; exit 1; }
  done
  grep -Eq 'MTTR[^0-9]*[0-9]+(\.[0-9]+)?[[:space:]]*(s|min|minutes|seconds)' "$POSTMORTEM"
  grep -Eq '^\|.*\|.*Action.*\|' "$POSTMORTEM" || grep -Eqi 'action item' "$POSTMORTEM"
  grep -Eq 'UTC' "$POSTMORTEM"
  if grep -Eqi '(password|api[-_]?key|token)[[:space:]]*[:=]' "$POSTMORTEM"; then
    echo "ERROR: secret-like value in postmortem"; exit 1
  fi
  git diff --check
  ```
  The action item implementation must be in the same or a linked commit with its own pass/fail verification command run and captured; "looks good in Grafana" is not verification. Ensure postmortem is blameless and MTTR is computed from recorded timestamps, not guessed.
- **Failure/rollback:** If the incident simulation causes unrecoverable cluster failure, restore via Phase 6 recreate procedure (`scripts/bootstrap.sh` then Argo CD sync); record actual downtime in the postmortem. If an action item breaks a gate, revert it and leave the postmortem action as "reverted, follow-up" rather than fabricating completion. Do not delete the postmortem; update it if facts change. No secrets in postmortem/evidence.
- **Doc updates:** `docs/POSTMORTEMS/<date>-<incident>.md`, `docs/RUNBOOK.md` (updated with gaps found), `docs/DECISIONS.md` if a design change results, `docs/evidence/README.md`, `CHANGELOG.md`.

### 9.7 Phase 9 gate, stretch evaluation, and tag

- **Goal:** Verify Phase 9 exit criteria, record why Velero/Chaos Mesh remain stretch-only, encode checks, and tag `phase-9-baseline`.
- **Prerequisites:** Steps 9.1–9.6 verified; `data-demo` healthy; alerts resolved; postmortem committed; all tests restored to baseline values.
- **Primary artifacts:** `scripts/verify-phase-9.sh` (RPO/RTO + backup/restore evidence, data-demo bound/ready and isolated, chaos evidence recovered, load/HPA evidence, postmortem + action item evidence, prod `chaos.enabled: false`, no `latest`, forge namespaces stateless), `docs/DECISIONS.md` stretch evaluation note (or ADR-0013 update), evidence `docs/evidence/phase-9/9.7-phase-9-verify.txt`, tag `phase-9-baseline`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/verify-phase-9.sh
  bash scripts/verify-phase-9.sh 2>&1 | tee docs/evidence/phase-9/9.7-phase-9-verify.txt
  bash scripts/check-no-latest.sh
  kubectl --context kind-infraforge -n data-demo wait --for=jsonpath='{.status.phase}'=Bound pvc/data-demo --timeout=60s
  kubectl --context kind-infraforge -n data-demo rollout status deploy/data-demo --timeout=120s
  for f in 9.2-data-demo.txt 9.3-backup-restore.txt 9.4-chaos.txt 9.5-load-hpa.txt 9.6-incident.txt; do
    test -s "docs/evidence/phase-9/$f" || { echo "missing evidence: $f"; exit 1; }
  done
  test "$(yq -r '.chaos.enabled' charts/forge-api/environments/prod/values.yaml)" = "false"
  test "$(yq -r '.failureRate' charts/forge-api/environments/prod/values.yaml)" = "0"
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  git diff --check
  test -z "$(git status --porcelain)"
  if ! git rev-parse -q --verify "refs/tags/phase-9-baseline" >/dev/null; then git tag -a phase-9-baseline -m "Phase 9 baseline"; fi
  test "$(git rev-list -n 1 phase-9-baseline)" = "$(git rev-parse HEAD)"
  ```
- **Failure/rollback:** Fix missing evidence or failing checks by repeating the specific experiment; do not backfill evidence by hand. If a postmortem action item is incomplete, move it to follow-ups with status, but at least one verified action must remain for the gate. Optional Velero/Chaos Mesh attempt requires an ADR resource-budget decision first; if it threatens the 6 GB baseline, record "not adopted" with reasons and remove temporary artifacts. Remove only the local tag if wrong. No cluster deletion.
- **Doc updates:** `README.md` (Phase 9 status), `ROADMAP.md`, `docs/RELIABILITY.md` (final), `docs/ARCHITECTURE.md` (actual resource footprint), `docs/evidence/README.md` (phase 9 summary), `CHANGELOG.md`.

## Phase 10 — Reproducibility, portfolio packaging, and final verification

**Goal:** make the project operable from a clean checkout with unified commands, accurate documentation, and an evidence pack that substantiates every claim.
**Exit criteria:** a documented `task` entrypoint runs the full verification suite; a clean-room clone + fresh cluster bootstrap passes the gates; README/architecture/cost/ADR/roadmap statements match verified reality; final annotated tag `v1.0.0` marks the portfolio baseline.
**Prerequisites:** Phases 1–9 gates passed in dependency order; GitHub remote reachable; all baseline changes merged to `main`; Phase 4–9 tags present.
**Out of scope:** stretch goals not adopted earlier (VPS/k3s, Loki/Tempo/OTel, Velero, Chaos Mesh, service mesh, Vault/ESO, multi-cluster, Renovate, cert-manager/TLS, policy enforcement CNI, SLSA attestations, multi-arch). They remain documented backlog items.

### 10.1 Taskfile and unified commands

- **Goal:** Pin `task` (go-task) and expose idempotent, non-interactive commands for bootstrap, verification, evidence capture, load, and guarded destroy.
- **Prerequisites:** Phase 9 gate; `task` pinned per verified release and recorded in `docs/TOOLS.md`; existing scripts have clear args.
- **Primary artifacts:** `Taskfile.yml` (version 3; tasks `tools-check`, `no-latest`, `verify-manifests`, `verify-signature`, `verify-phase-4`..`verify-phase-9`, `verify-all`, `bootstrap`, `observability-install`, `destroy`, `load-test`, `evidence-check`; shell bash; every command refuses unknown cluster context). `bootstrap` is idempotent: it runs `scripts/cluster-create.sh` when the cluster is absent, then `scripts/bootstrap.sh`, then waits for the Argo CD root Application; it must fail if an existing cluster does not match the pinned kind config. Also updates to `scripts/*.sh` as needed, `docs/TOOLS.md`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  task --version
  task --list
  task no-latest
  task verify-manifests
  bash -n scripts/*.sh
  task verify-all 2>&1 | tee docs/evidence/phase-10/10.1-task-verify-all.txt
  grep -q '^verify_all=passed$' docs/evidence/phase-10/10.1-task-verify-all.txt
  ```
  `verify-all` must run the phase verification scripts plus `check-no-latest`, formatting checks, and evidence/manifest presence without `continue-on-error`; any failure must return non-zero. `destroy` task must require `--yes` and verify `kubectl config current-context` is `kind-infraforge`.
- **Failure/rollback:** If a task fails, fix the underlying script rather than marking the task optional; do not add `|| true` or `ignore_error`. If `task` cannot be installed on the host, record the blocker and stop; do not substitute `make` silently without an ADR update. Rollback: revert Taskfile/scripts commit; no cluster change.
- **Doc updates:** `docs/TOOLS.md` (`task` version and install), `README.md` (commands use `task`), `docs/RUNBOOK.md` §3, `CHANGELOG.md`.

### 10.2 Architecture, state, and security documentation reconciliation

- **Goal:** Bring `docs/ARCHITECTURE.md`, `docs/GITOPS.md`, `docs/CI.md`, `docs/IAC.md`, `docs/RELIABILITY.md`, `docs/slo.md`, `docs/DECISIONS.md`, and `docs/RUNBOOK.md` in line with the implemented repository (paths, tool versions, ports, hosts, commands, actual resource usage).
- **Prerequisites:** Step 10.1 verified; actual file tree and resource footprint available (`kubectl --context kind-infraforge top nodes`, `kubectl --context kind-infraforge top pods -A`).
- **Primary artifacts:** updated docs above, plus `docs/ARCHITECTURE.md` with a Mermaid diagram of request/GitOps/CI flows if missing encoded as text; reconciled ADR index and final ADR statuses; a single-source version table in `docs/TOOLS.md` matching `scripts/versions.env`; `scripts/check-docs.sh` and `scripts/check-docs-versions.sh` (one may wrap the other).
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  # Every path referenced by backticks in the core docs that looks like a repo path must exist or be explicitly marked planned/stretch:
  for doc in README.md ROADMAP.md docs/ARCHITECTURE.md docs/GITOPS.md docs/CI.md docs/IAC.md docs/RELIABILITY.md docs/RUNBOOK.md; do
    test -s "$doc" || { echo "missing doc: $doc"; exit 1; }
  done
  # Verify tool versions in docs match scripts/versions.env:
  bash scripts/check-docs-versions.sh
  # Every path referenced in the docs must exist or be explicitly marked planned/stretch, and no machine-specific paths:
  bash scripts/check-docs.sh
  # Verify ADR identifiers are unique:
  test "$(grep -E '^## ADR-[0-9]{4}' docs/DECISIONS.md | awk '{print $2}' | sort | uniq -d | wc -l)" -eq 0
  ```
  `scripts/check-docs.sh` must fail closed: missing core docs, stale `gitops/environments/*` paths, machine-specific paths (`/home/<user>`, drive letters), duplicate ADR numbers, or a docs tool version that disagrees with `scripts/versions.env` all exit non-zero. `check-docs-versions.sh` may be a thin wrapper or folded into `check-docs.sh`; keep one entrypoint and reference it consistently.
- **Failure/rollback:** If resource footprint exceeds the documented budget, stop and follow ADR-0002 constrained-profile reductions; do not delete claims to make docs pass without fixing reality. Documentation-only rollback = revert commit. No cluster change.
- **Doc updates:** all documents listed; `CHANGELOG.md`.

### 10.3 Evidence pack, demo script, and claim index

- **Goal:** Ensure every README/roadmap/resume claim maps to a dated evidence file with commit SHA, environment, command, and observed result, and write a repeatable demo walkthrough.
- **Prerequisites:** Steps 10.1–10.2 verified; evidence directories `docs/evidence/phase-{1..10}/` exist with the files referenced by phase gates.
- **Primary artifacts:** `docs/evidence/README.md` completed with a claim → evidence table and recording metadata, `docs/evidence/ENVIRONMENT.md` (OS, kernel, RAM, CPU, tool versions, `git rev-parse HEAD`, date UTC), `docs/DEMO.md` (step-by-step bring-up, GitOps change, rollback, alert, canary failure, backup/restore, load/HPA demo, and a reference to the demo GIF/video), `docs/demo/` (small compressed demo GIF/video) or an external media link referenced from `docs/DEMO.md`, missing evidence captured by re-running steps (never fabricated), `scripts/check-evidence.sh`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  bash -n scripts/check-evidence.sh
  bash scripts/check-evidence.sh 2>&1 | tee docs/evidence/phase-10/10.3-evidence-pack.txt
  test -s docs/evidence/ENVIRONMENT.md
  grep -Eq '[0-9a-f]{40}' docs/evidence/ENVIRONMENT.md
  for f in docs/evidence/phase-4/4.4-drift.txt docs/evidence/phase-4/4.5-git-revert.txt \
           docs/evidence/phase-5/5.6-traceability.txt docs/evidence/phase-6/6.3-recreate.txt \
           docs/evidence/phase-7/7.5-alert-runbook.txt docs/evidence/phase-7/7.6-break-observe-recover.md \
           docs/evidence/phase-8/8.3-healthy-rollout.txt docs/evidence/phase-8/8.4-unhealthy-rollback.txt \
           docs/evidence/phase-9/9.3-backup-restore.txt docs/evidence/phase-9/9.4-chaos.txt \
           docs/evidence/phase-9/9.5-load-hpa.txt docs/evidence/phase-9/9.6-incident.txt; do
    test -s "$f" || { echo "missing evidence file: $f"; exit 1; }
  done
  if grep -RInE '(password|api[-_]?key|token|BEGIN (RSA|EC|OPENSSH) PRIVATE KEY)[[:space:]]*[:=]' docs/evidence docs/POSTMORTEMS; then
    echo "ERROR: possible secret material in evidence"; exit 1
  fi
  test -s docs/DEMO.md
  find docs/demo -maxdepth 1 -type f \( -iname '*.gif' -o -iname '*.mp4' -o -iname '*.webm' \) 2>/dev/null | grep -q . \
    || grep -Eqi 'docs/demo/[^ )]+\.(gif|mp4|webm)|https?://[^ )]+' docs/DEMO.md
  git diff --check
  ```
  `check-evidence.sh` must fail if any required evidence file lacks the standard header (date, commit, environment, command, result) or contains placeholder text like `TBD`/`<fill>`; do not weaken the check to pass. Redact any accidental tokens before committing, rotate the value if real. `docs/DEMO.md` must reference the recorded demo GIF/video (small compressed file under `docs/demo/` or external link); do not fabricate a recording or commit a large binary.
- **Failure/rollback:** If evidence is missing, re-run the corresponding step on the current commit after confirming the cluster is healthy; do not copy old evidence under a new SHA. If a secret is found in the working tree, stop, remove it, rotate the secret if exposed, and record the incident response. Rollback = revert commit; never rewrite public history to hide a secret without rotation.
- **Doc updates:** `docs/evidence/README.md`, `docs/DEMO.md`, `docs/evidence/ENVIRONMENT.md`, `README.md` evidence links, `CHANGELOG.md`.

### 10.4 README, cost model, roadmap status, and ADR finalization

- **Goal:** Make the public-facing README and roadmap honest and current: verified capabilities only, cost/constraints, architecture summary, quickstart, project layout, evidence links, non-goals, and stretch backlog. Record a $0 local cost model and resource footprint.
- **Prerequisites:** Steps 10.1–10.3 verified.
- **Primary artifacts:** updated `README.md`, `ROADMAP.md` (all phases checked off with commit/tag), `docs/DECISIONS.md` (all ADRs accepted/final with statuses), `docs/COST.md` or cost section in README (`$0/month`, host requirements, optional upgrade path), `CHANGELOG.md` `[Unreleased]` / release entry for `v1.0.0`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  test -s README.md
  for key in 'Quickstart' 'Architecture' 'Evidence' 'Non-goals' 'Stretch'; do
    grep -Eqi "$key" README.md || { echo "README missing: $key"; exit 1; }
  done
  grep -Eq '\$0' README.md
  grep -Eq 'kind-infraforge' README.md
  test -s docs/COST.md
  grep -Eq '\$0' docs/COST.md
  grep -Eqi 'never use .*latest|no .*latest|pinning policy' README.md
  if grep -REq '^[[:space:]]*image:[[:space:]]*[^[:space:]]+:latest[[:space:]]*$' README.md docs/*.md; then
    echo "ERROR: example uses a floating latest tag"; exit 1
  fi
  bash scripts/check-docs.sh
  grep -Eq '^## \[(Unreleased|1\.0\.0)\]' CHANGELOG.md
  git diff --check
  ```
  Verify every status claim links to an existing evidence file; `check-docs.sh` should assert that each linked evidence path exists. Do not claim stretch items as implemented.
- **Failure/rollback:** If a claim cannot be backed by evidence from 10.3, downgrade it to planned/stretch or run and capture the missing verification; never inflate claims. Documentation-only rollback = revert commit; no cluster change.
- **Doc updates:** `README.md`, `ROADMAP.md`, `docs/DECISIONS.md`, `CHANGELOG.md`, `docs/COST.md`.

### 10.5 Clean-room verification from fresh clone and fresh cluster

- **Goal:** Prove reproducibility: clone the repository into a clean directory at the candidate commit, recreate the cluster, run the documented bootstrap and `task verify-all`, and capture results.
- **Prerequisites:** Step 10.4 verified; all changes pushed to `main`; sealed-secrets key backup available at `$HOME/infraforge-backups/sealed-secrets-key.yaml`; no unrelated clusters with name `infraforge`; GitHub repo public or GHCR readable.
- **Primary artifacts:** `scripts/clean-room-verify.sh` (requires `--yes`, fetches origin URL + commit, clones to a temp dir, optionally destroys/rebuilds cluster via guarded scripts, runs bootstrap and verify-all, writes evidence), evidence `docs/evidence/phase-10/10.5-clean-room.txt`, timestamped log of tool versions.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/clean-room-verify.sh
  bash scripts/check-evidence.sh
  if [ -n "$(git status --porcelain)" ]; then echo "ERROR: working tree must be clean before clean-room run"; exit 1; fi
  # From a fresh clone (does not modify the working checkout):
  CLEAN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/infraforge-cleanroom.XXXXXX")"
  git clone "$(git remote get-url origin)" "$CLEAN_DIR"
  git -C "$CLEAN_DIR" checkout "$(git rev-parse HEAD)"
  test -f "$CLEAN_DIR/Taskfile.yml"
  (cd "$CLEAN_DIR" && bash -n scripts/*.sh && task verify-manifests)
  # Full cluster clean room (guarded, documented):
  kubectl config current-context | grep -qx kind-infraforge
  bash scripts/clean-room-verify.sh --yes --repo-url "$(git remote get-url origin)" \
    --commit "$(git rev-parse HEAD)" 2>&1 | tee docs/evidence/phase-10/10.5-clean-room.txt
  grep -q '^clean_room_result=passed$' docs/evidence/phase-10/10.5-clean-room.txt
  kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 5m
  curl -fsS -H 'Host: forge.local' http://localhost/readyz
  rm -rf "$CLEAN_DIR"
  ```
  Note: `clean-room-verify.sh` must abort unless `kubectl config current-context` is `kind-infraforge` and `kind get clusters` contains `infraforge`; it must back up the sealed-secrets key before destroy and restore it via bootstrap; it must run cluster recreate and full verification, failing on any non-zero step. Running it destroys local cluster state by design — back up the key first and do not run against shared clusters.
- **Failure/rollback:** If clean-room fails, keep the log and fix the root cause (missing script, undocumented env, stale pin), push, and rerun from the new commit. If the rebuild fails mid-way, run `scripts/destroy.sh --yes` only after context check and `scripts/bootstrap.sh` once fixed; restore the sealed-secrets key backup before verifying secrets. Do not weaken `verify-all`. Record the failed attempt and the fix in evidence/changelog.
- **Doc updates:** `docs/evidence/phase-10/10.5-clean-room.txt`, `docs/RUNBOOK.md` §5.7 (clean-room), `docs/evidence/README.md`, `CHANGELOG.md`.

### 10.6 Stretch backlog, final gate, and `v1.0.0` tag

- **Goal:** Record stretch items with prerequisites, resource estimates, and when to reconsider; run the final full gate; tag annotated `v1.0.0`; publish release notes/checklist.
- **Prerequisites:** Step 10.5 verified; all phase gates passed; working tree clean.
- **Primary artifacts:** `scripts/verify-phase-10.sh` (fails unless the planning marker is gone, task entrypoints exist, clean-room evidence has `clean_room_result=passed`, docs/evidence checks pass, all phase evidence exists, Argo CD apps are Synced, and no `latest`; prints `phase_10_verify=passed` only on success); updated `ROADMAP.md` stretch backlog table (VPS/k3s, Loki, Tempo/OTel, Velero, Chaos Mesh, service mesh, Vault/ESO, multi-cluster, Renovate, cert-manager/TLS, policy-enforcing CNI, SLSA attestations, multi-arch) with estimated memory and non-blocking status; `CHANGELOG.md` final release section; evidence `docs/evidence/phase-10/10.6-final-gate.txt`; annotated tag `v1.0.0`.
- **Verification:**
  ```bash
  cd "$(git rev-parse --show-toplevel)"
  source scripts/versions.env
  bash -n scripts/verify-phase-10.sh
  bash scripts/verify-phase-10.sh 2>&1 | tee docs/evidence/phase-10/10.6-final-gate.txt
  grep -q '^phase_10_verify=passed$' docs/evidence/phase-10/10.6-final-gate.txt
  if grep -qE '^<!-- PLAN-[A-Z]+ -->$' docs/EXECUTION_PLAN.md; then echo "ERROR: planning marker still present"; exit 1; fi
  task verify-all 2>&1 | tee docs/evidence/phase-10/10.6-task-verify-all.txt
  grep -q '^verify_all=passed$' docs/evidence/phase-10/10.6-task-verify-all.txt
  bash scripts/check-no-latest.sh
  bash scripts/check-evidence.sh
  test "$(kubectl --context kind-infraforge config current-context)" = "kind-infraforge"
  kubectl --context kind-infraforge get applications -n argocd -o jsonpath='{range .items[*]}{.status.sync.status}{"\n"}{end}' | sort -u | grep -qx Synced
  git diff --check
  if [ -n "$(git status --porcelain)" ]; then echo "ERROR: dirty working tree"; exit 1; fi
  if ! git rev-parse -q --verify "refs/tags/v1.0.0" >/dev/null; then
    git tag -a v1.0.0 -m "InfraForge local-first GitOps platform v1.0.0"
  fi
  test "$(git rev-list -n 1 v1.0.0)" = "$(git rev-parse HEAD)"
  git push origin v1.0.0
  ```
  Confirm all phase contracts remain accurate after the final doc reconciliation; if any artifact path or command changed, update this plan and the referencing docs in the same change. Do not create the tag if any gate fails.
- **Failure/rollback:** If `v1.0.0` was created locally on the wrong commit, delete only the local tag (`git tag -d v1.0.0`) and recreate after fixing; if already pushed incorrectly, coordinate a new patch release rather than force-moving a public tag unless no one has consumed it and it is documented. Do not delete evidence or cluster state after the tag; leave the cluster running but document stop/destroy commands. Re-run failed gates; never bypass them to finish.
- **Doc updates:** `README.md` (release/version), `ROADMAP.md` (final status + stretch table), `CHANGELOG.md` (`[1.0.0] - <date>`), `docs/DECISIONS.md` (final statuses), `docs/evidence/README.md` (final index), `docs/RUNBOOK.md` (final).

---

*This plan is planning-only. All commands, artifact paths, and acceptance checks are contracts for subsequent implementation steps; any deviation requires an ADR update before changing the contract.*
