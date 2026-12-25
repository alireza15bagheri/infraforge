# InfraForge

> A local-first, GitOps-operated Kubernetes platform built to demonstrate the full DevOps lifecycle: **provision → package → deploy → secure → observe → release → recover**.

**Status: Phase 1 complete (Steps 1.1–1.7 verified; 2026-12-23 local / 2026-12-22 UTC); Phase 2 in progress (Steps 2.1–2.4 verified 2026-12-25 local / 2026-12-23–24 UTC).** Steps 1.1 and 1.2 were verified inside WSL2 (Ubuntu 26.04.1 LTS) with native Docker Engine, and `bash scripts/verify-tools.sh --strict` passes against the exact pins in `scripts/versions.env`, including digest-pinned `KIND_NODE_IMAGE`, `BUSYBOX_IMAGE`, `GO_BUILDER_IMAGE`, and `RUNTIME_BASE_IMAGE`. Step 1.3 created and verified the single-node `kind` cluster `infraforge` (context `kind-infraforge`); the node is Ready, `/readyz` is `ok`, the default `standard` StorageClass exists, and ports 80/443 map to localhost. Step 1.4 seeded `forge-dev` with restricted Pod Security labels and passed a digest-pinned DNS smoke test. Step 1.5 added the minimal `forge-api` Go 1.27.5 service, unit tests, a basic PSS-compatible Dockerfile, raw Deployment/Service manifests, and `scripts/smoke-workload.sh`. Step 1.6 loaded `forge-api:0.1.0` into kind, deployed the raw manifests to `forge-dev`, and verified a 1/1 rollout under restricted PSS plus the port-forward smoke test. Step 1.7 added the repeatable Phase 1 gate `scripts/verify-phase-1.sh` (`verify_phase_1=passed`), which checks cluster/context readiness, PSS labels, deployment readiness, no `:latest` manifests, and the port-forward endpoint contract; the baseline is tagged `phase-1-baseline`. The cluster runs under the ADR-0002 constrained profile (4.80 GiB Docker-visible RAM, below the 6 GB working baseline). Phase 1 evidence is recorded through [`docs/evidence/phase-1/1.7-phase-1-verify.txt`](docs/evidence/phase-1/1.7-phase-1-verify.txt). Step 2.1 replaced the basic Alpine build with a digest-pinned `golang:1.27.5` builder and `gcr.io/distroless/static-debian13:nonroot` runtime, static `CGO_ENABLED=0` binary, UID/GID `65532:65532`, OCI labels, tightened `.dockerignore`, and `scripts/build-image.sh`; `scripts/verify-tools.sh --strict` now also verifies the new builder/runtime pins and Dockerfile defaults, and build/shell-absence/static-link/smoke checks passed. Step 2.2 added fail-closed `--output` digest capture to `scripts/build-image.sh`, built `forge-api:0.2.0` once at digest `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`, pinned the raw Deployment to `forge-api@sha256:74578...` with version labels `0.2.0`, deployed it in kind, and verified rollout, Deployment/pod image ID, port-forward smoke, and the Phase 1 gate (a local kind digest-name resolution issue was resolved by registering the loaded image under its digest name in node containerd; `docs/RUNBOOK.md` §5.1). Step 2.3 added `scripts/verify-runtime-security.sh` and proved the running pod's security settings (non-root UID/GID `65532:65532`, read-only rootfs, all capabilities dropped, `allowPrivilegeEscalation: false`, `RuntimeDefault` seccomp, `noNewPrivileges`, digest-pinned image/`imageID`, and failed `/bin/sh`, `/bin/bash`, `/bin/ash` exec probes; `verify_runtime_security=passed`). Step 2.4 pinned checksum-verified Trivy `v0.77.0` in `scripts/versions.env`/`docs/TOOLS.md`, extended `verify-tools.sh --strict` for it, added `scripts/scan-image.sh` (local-only HIGH/CRITICAL gate with `--exit-code 1`, no ignore rules), and recorded the `forge-api:0.2.0` baseline: `23,282,679` bytes, `14` layers, and 0 HIGH/CRITICAL findings (`scan_image=passed`). Phase 2 evidence covers [`docs/evidence/phase-2/2.1-hardened-image.txt`](docs/evidence/phase-2/2.1-hardened-image.txt), [`docs/evidence/phase-2/2.2-digest.txt`](docs/evidence/phase-2/2.2-digest.txt), [`docs/evidence/phase-2/2.3-runtime-security.txt`](docs/evidence/phase-2/2.3-runtime-security.txt), [`docs/evidence/phase-2/2.4-image-size.txt`](docs/evidence/phase-2/2.4-image-size.txt), and [`docs/evidence/phase-2/2.4-trivy.txt`](docs/evidence/phase-2/2.4-trivy.txt), with the image contract, baseline table, and promotion rule in [`docs/IMAGE.md`](docs/IMAGE.md). **Next up is Step 2.5 (Phase 2 gate, check scripts, and baseline tag).**

## Executive overview

InfraForge is a portfolio-grade platform-engineering project. It runs a deliberately small HTTP reference workload (`forge-api`) on a single-node `kind` cluster on Linux, delivers it through GitHub Actions and Argo CD, observes it with Prometheus and Grafana, releases it with Argo Rollouts canaries, and proves recovery through backup/restore, load, and controlled failure exercises.

The workload is intentionally minimal. **The platform is the product.**

## What this demonstrates

- Reproducible local Kubernetes infrastructure with pinned tool and image versions.
- Immutable container images: multi-stage builds, non-root runtime, read-only root filesystem, digest-pinned deployment.
- GitOps delivery with Argo CD: Git is the source of truth, drift is detected and reconciled, rollback is a `git revert`.
- A CI supply chain: tests, vulnerability scanning, SBOM generation, keyless signing, and digest promotion.
- Observability and SRE foundations: golden-signal dashboards, SLIs/SLOs, error budgets, burn-rate alerts, and runbooks.
- Progressive delivery: Argo Rollouts canary analysis driven by real Prometheus metrics, with automatic rollback of unhealthy releases.
- Reliability engineering: PVC backup/restore, controlled failure injection, k6 load tests, HPA behavior, incident simulation, MTTR, and a blameless postmortem.
- Documentation as an artifact: ADRs, runbooks, evidence, and a bring-up guide a reviewer can follow.

## Architecture at a glance

```text
Developer workstation (Linux / WSL2)
  git push, kubectl, curl, k6, cosign verify
        │
        ▼
GitHub repository ──► GitHub Actions ──► Trivy / Syft / Cosign ──► GHCR (digest)
        │                                                              │
        │ GitOps PR updates digest                                     │
        ▼                                                              │
Argo CD (app-of-apps) ──► Argo Rollouts canary ──► Prometheus analysis
        │                                              │
        ▼                                              ▼
kind cluster: forge-dev / forge-staging / forge-prod  Prometheus + Grafana + Alertmanager
  workload: forge-api + minimal status page           observability namespace
  platform: Argo CD, Rollouts, Sealed Secrets, ingress-nginx, metrics-server
```

See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) for layers, state boundaries, trust boundaries, and failure domains.

## Workload contract

`forge-api` is a stateless Go reference service. Its behavior is intentionally small and stable:

| Endpoint | Method | Behavior |
|----------|--------|----------|
| `/` | GET | Static HTML status page with version/commit and links to health, readiness, version, and metrics |
| `/version` | GET | JSON version, commit, build date, and Go version |
| `/healthz` | GET | Fast liveness check; no external dependencies |
| `/readyz` | GET | Readiness check; reflects whether the process is ready to serve |
| `/metrics` | GET | Prometheus metrics, including `forge_api_http_requests_total`, `forge_api_http_request_duration_seconds`, and `forge_api_build_info` |
| `/chaos` | POST | Test-only fault injection (`error`, `latency`, `off`); returns 404 unless `CHAOS_ENABLED=true` |

No business features, user accounts, billing, or separate frontend. The service is stateless and stores no data. The status page is embedded in the binary and uses no external assets. The raw manifests in `workloads/forge-api/deploy/raw/` target `forge-dev` with PSS `restricted`-compatible security settings.

## Constraints and locked defaults

| Area | Baseline |
|------|----------|
| Host | Linux (Debian/Ubuntu or RHEL family; exact distro recorded in Phase 1). Windows users run the same bash steps in WSL2. |
| Memory | **6 GB working baseline**; **4 GB constrained profile**. 8 GB is recommended for stretch components. No cloud or paid resources. |
| Cluster | Local single-node `kind` cluster named `infraforge` only. |
| Cost | **$0/month**. No cloud accounts, domain, or TLS dependency in the core lifecycle. |
| Time | 5–8 hours/week over approximately 16 weeks. |
| Repository | Monorepo: `platform/`, `workloads/`, `charts/`, `gitops/`, `infra/`, `scripts/`, `docs/`. |
| Demo surface | Minimal status page served by `forge-api` at `/`; no separate product frontend. |
| Environments | One cluster with `forge-dev`, `forge-staging`, and `forge-prod` namespaces/overlays. Not separate clusters. |
| CI / registry | GitHub Actions + GHCR + keyless Cosign. Requires a GitHub remote and `gh` authentication before Phase 5. |

The 4 GB profile is a real constraint, not a marketing claim: the full lifecycle (kind control plane + Argo CD + observability + Rollouts + ingress) is sized for 6 GB. On 4 GB, the plan gates heavier components and defers stretch add-ons. See ADR-0002 in [`docs/DECISIONS.md`](docs/DECISIONS.md).

**Pinning policy:** never use `latest` tags. Images deployed to the cluster are referenced by digest, Helm charts by exact version, base images by digest, and GitHub Actions by full commit SHA (with a version comment). See [`AGENTS.md`](AGENTS.md).

## Non-goals

- Building a feature-rich business application, product frontend, billing, or multi-tenant SaaS.
- Cloud-first infrastructure, managed Kubernetes, or recurring cloud spend in the core plan.
- Service mesh, secrets vault, multi-cluster operation, external job store, or advanced telemetry as blocking requirements.
- Certification pursuit without working, verifiable artifacts.
- Treating manual dashboard inspection as sufficient evidence.

## Planned repository layout

```text
.
├── README.md
├── ROADMAP.md
├── AGENTS.md
├── CHANGELOG.md
├── docs/
│   ├── ARCHITECTURE.md
│   ├── DECISIONS.md
│   ├── EXECUTION_PLAN.md
│   ├── RUNBOOK.md
│   ├── POSTMORTEMS/
│   │   └── TEMPLATE.md
│   └── evidence/
│       └── README.md
├── platform/                 # kind config, namespaces, platform add-on values
├── workloads/forge-api/      # minimal reference service, Dockerfile, tests
├── charts/forge-api/         # Helm chart + environments/{dev,staging,prod}/values.yaml (Phase 3)
├── gitops/                   # app-of-apps root and Application manifests (Phase 4)
├── infra/                    # OpenTofu code (Phase 6)
├── scripts/                  # deterministic verification and bootstrap helpers
├── load/k6/                  # k6 load tests (Phase 9)
└── Taskfile.yml              # bring-up/verify/teardown entry points (Phase 10)
```

Phase 1 artifacts present now: `scripts/verify-tools.sh`, `scripts/versions.env`, `scripts/cluster-create.sh`, `scripts/cluster-delete.sh`, `scripts/smoke-workload.sh`, `scripts/verify-phase-1.sh`, `platform/kind/kind-config.yaml`, `platform/namespaces/forge-dev.yaml`, `workloads/forge-api/` (Go service, tests, Dockerfile, and raw manifests), `docs/TOOLS.md`, and `docs/evidence/phase-1/` (inventory, toolchain, kind cluster, cluster smoke, workload, raw-deploy, and Phase 1 gate evidence). Phase 2 artifacts added so far: hardened `workloads/forge-api/Dockerfile` and `.dockerignore`, `scripts/build-image.sh` (single build with digest `--output` capture), digest-pinned `workloads/forge-api/deploy/raw/deployment.yaml`, `scripts/verify-runtime-security.sh`, `scripts/scan-image.sh` (pinned Trivy HIGH/CRITICAL gate), `docs/IMAGE.md`, and `docs/evidence/phase-2/` (`2.1-hardened-image.txt`, `2.2-digest.txt`, `2.3-runtime-security.txt`, `2.4-image-size.txt`, and `2.4-trivy.txt`). Directories above are targets for the phases that create them.

## Quickstart

### Current verified flow (WSL2 / native Linux)

The commands below reflect the verified Phase 1 and Steps 2.1–2.4 state and were executed in WSL2 Ubuntu 26.04; install the pinned tools from [`docs/TOOLS.md`](docs/TOOLS.md) first. Clean-clone bring-up as one procedure is still validated in Phase 10.

```bash
cd "$(git rev-parse --show-toplevel)"
bash scripts/verify-tools.sh --strict
bash scripts/cluster-create.sh
kubectl --context kind-infraforge apply -f platform/namespaces/forge-dev.yaml
(cd workloads/forge-api && go test ./... && go vet ./...)
bash scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt
export DIGEST="$(cat dist/image-digest.txt)"
test "$(docker image inspect forge-api:0.2.0 --format '{{.Id}}')" = "$DIGEST"
yq -i '.spec.template.spec.containers[0].image = "forge-api@" + strenv(DIGEST)' workloads/forge-api/deploy/raw/deployment.yaml
kind load docker-image forge-api:0.2.0 --name infraforge
# Local kind digest-reference caveat (RUNBOOK §5.1): register the loaded tag under its digest name
docker exec infraforge-control-plane ctr -n k8s.io images tag --force --skip-reference-check \
  'docker.io/library/forge-api:0.2.0' "docker.io/library/forge-api@${DIGEST}"
kubectl --context kind-infraforge apply -f workloads/forge-api/deploy/raw/
kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
bash scripts/verify-phase-1.sh
bash scripts/verify-runtime-security.sh
bash scripts/scan-image.sh forge-api:0.2.0
```

Expected: the single-node `kind` cluster `infraforge` exists with context `kind-infraforge`; `forge-api` rolls out `1/1` in `forge-dev` under restricted PSS at the captured digest (`forge-api@$DIGEST`); the gate prints `verify_phase_1=passed`, including the port-forward `/healthz`, `/readyz`, `/version` (`0.2.0`), `/`, `/metrics`, and disabled `POST /chaos` checks; the runtime security script prints `verify_runtime_security=passed`; and the vulnerability gate prints `scan_image=passed` (0 HIGH/CRITICAL findings). To tear down later: `bash scripts/cluster-delete.sh --yes` (requires current context `kind-infraforge`).

### Full-platform target flow (validated in Phase 10)

> **Not runnable yet.** Phases 2–10 add the hardened image, Helm packaging, GitOps, observability, and Taskfile. Until then, treat the commands as the target contract.

Target flow after Phase 10:

```bash
git clone <repo-url> infraforge
cd infraforge

# 1. Confirm pinned tools (install steps in docs/TOOLS.md), then create cluster and platform
task tools-check
task bootstrap

# 2. Confirm the cluster and GitOps state
kubectl --context kind-infraforge get nodes
kubectl --context kind-infraforge -n argocd get applications

# 3. Smoke-test the workload through the local ingress
curl -fsS -H 'Host: forge.local' http://localhost/healthz
curl -fsS -H 'Host: forge.local' http://localhost/readyz
curl -fsS -H 'Host: forge.local' http://localhost/version

# 4. Open the minimal status page
# Add "127.0.0.1 forge.local" to /etc/hosts, then browse http://forge.local/

# 5. Tear down the local cluster
task destroy
```

Windows users run the same bash flow inside WSL2. No step requires cloud credentials.

## Documentation map

| Document | Purpose |
|----------|---------|
| [`ROADMAP.md`](ROADMAP.md) | Phase-level scope, dependency order, exit criteria, timeboxes, non-goals, stretch goals. |
| [`docs/EXECUTION_PLAN.md`](docs/EXECUTION_PLAN.md) | Granular, standalone step checklist with verification and rollback checks. |
| [`docs/TOOLS.md`](docs/TOOLS.md) | Host baseline, Docker-visible memory checks, pinned toolchain and install notes, and current execution blockers. |
| [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md) | Layers, stateful data boundaries, trust boundaries, resource budget, failure domains. |
| [`docs/DECISIONS.md`](docs/DECISIONS.md) | ADR index and provisional/accepted decisions. |
| [`docs/RUNBOOK.md`](docs/RUNBOOK.md) | Health checks, alert response, recovery procedures, incident process. |
| [`docs/POSTMORTEMS/TEMPLATE.md`](docs/POSTMORTEMS/TEMPLATE.md) | Blameless postmortem template with MTTR and action-item tracking. |
| [`docs/evidence/README.md`](docs/evidence/README.md) | Evidence policy, structure, and index for verified outcomes. |
| [`AGENTS.md`](AGENTS.md) | Guardrails for AI-assisted implementation. |
| [`CHANGELOG.md`](CHANGELOG.md) | Keep a Changelog history, starting with the planning baseline. |

Future docs created by later phases include `docs/IMAGE.md`, `docs/CI.md`, `docs/GITOPS.md`, `docs/IAC.md`, `docs/slo.md`, `docs/RELIABILITY.md`, `docs/DEMO.md`, and `docs/COST.md`.

## Evidence policy

Claims must be backed by reproducible commands and captured output under `docs/evidence/<phase>/`. Evidence includes the commit SHA, environment, exact command, timestamp, and observed result. No secrets, kubeconfigs, tokens, or fabricated dashboard screenshots. See [`docs/evidence/README.md`](docs/evidence/README.md).

## License

Apache License 2.0. See [`LICENSE`](LICENSE).
