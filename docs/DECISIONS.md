# Architecture Decision Records

This file is the ADR index and decision log for InfraForge. Decisions are append-only: do not rewrite history; supersede an ADR with a new one and update the index.

## Conventions

- **Format:** Title, Status, Date, Context, Decision, Consequences, Verification impact.
- **Status values:** `Proposed`, `Provisional` (default locked for planning; revisit at the noted phase gate), `Accepted`, `Superseded by ADR-XXXX`, `Deprecated`.
- **When to add an ADR:** a choice affects architecture, security, operations, cost, or a phase exit criterion; a default is provisionally assumed; or a stretch component is considered.
- **Planning baseline:** 2026-12-18. ADRs marked `Provisional` are explicit assumptions that must be confirmed or superseded when the relevant phase runs.

## Index

| ADR | Title | Status | Date |
|-----|-------|--------|------|
| [0001](#adr-0001-local-first-kind-only-target) | Local-first, kind-only target | Accepted | 2026-12-18 |
| [0002](#adr-0002-resource-budget--6-gb-baseline-4-gb-constrained-profile) | Resource budget: 6 GB baseline, 4 GB constrained profile | Accepted | 2026-12-18 |
| [0003](#adr-0003-zero-cloud-budget-and-no-external-dependencies) | Zero cloud budget and no external dependencies | Accepted | 2026-12-18 |
| [0004](#adr-0004-monorepo-with-a-minimal-status-page) | Monorepo with a minimal status page | Accepted | 2026-12-18 |
| [0005](#adr-0005-reference-workload-forge-api) | Reference workload `forge-api` | Accepted | 2026-12-18 |
| [0006](#adr-0006-single-cluster-with-namespace-based-environments) | Single cluster with namespace-based environments | Accepted | 2026-12-18 |
| [0007](#adr-0007-argo-cd-app-of-apps-with-helm-value-overlays) | Argo CD app-of-apps with Helm value overlays | Accepted | 2026-12-18 |
| [0008](#adr-0008-ghcr-digest-promotion-and-keyless-cosign) | GHCR digest promotion and keyless Cosign | Provisional | 2026-12-18 |
| [0009](#adr-0009-sealed-secrets-for-local-secret-management) | Sealed Secrets for local secret management | Accepted | 2026-12-18 |
| [0010](#adr-0010-observability-lite-prometheusgrafana-stack) | Observability-lite Prometheus/Grafana stack | Accepted | 2026-12-18 |
| [0011](#adr-0011-argo-rollouts-canary-with-prometheus-analysis) | Argo Rollouts canary with Prometheus analysis | Accepted | 2026-12-18 |
| [0012](#adr-0012-opentofu-for-kind-and-namespaces-with-local-state) | OpenTofu for kind and namespaces with local state | Provisional | 2026-12-18 |
| [0013](#adr-0013-native-reliability-tooling-before-velerochaos-mesh) | Native reliability tooling before Velero/Chaos Mesh | Accepted | 2026-12-18 |
| [0014](#adr-0014-version-pinning-and-no-latest-tags) | Version pinning and no `latest` tags | Accepted | 2026-12-18 |
| [0015](#adr-0015-16-week-cadence-at-58-hoursweek) | 16-week cadence at 5–8 hours/week | Accepted | 2026-12-18 |
| [0016](#adr-0016-dependabot-for-dependency-automation) | Dependabot for dependency automation | Accepted | 2026-12-18 |

---

## ADR-0001: Local-first, kind-only target

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The project must run at $0 on a Linux host with 4–6 GB RAM, and the learner needs a reproducible Kubernetes control plane for the full lifecycle.

**Decision:** The core target is a single-node `kind` cluster named `infraforge`, created from a pinned node image. VPS/k3s and managed Kubernetes are not core.

**Consequences:** No cloud cost or account dependency. `kind` shares host memory, so the control plane and add-ons must be resource-capped. Single-node operation is a single failure domain; the project demonstrates recovery, not high availability. A future VPS/k3s target requires a new ADR.

**Verification impact:** Every cluster command targets `kind-infraforge`. Phase 1 verifies `kubectl --context kind-infraforge get nodes`; Phase 6 verifies destroy/recreate from code. **Implementation note (2026-12-19):** Step 1.3 created the single-node cluster from `platform/kind/kind-config.yaml` using the digest-pinned node image and context `kind-infraforge`; lifecycle scripts are `scripts/cluster-create.sh` and `scripts/cluster-delete.sh`.

---

## ADR-0002: Resource budget — 6 GB baseline, 4 GB constrained profile

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The host may have 4 GB or 6 GB RAM, and the exact distro is not yet chosen (Debian/Ubuntu or RHEL family). The full lifecycle (kind control plane, Argo CD, ingress, metrics-server, reduced kube-prometheus-stack, Argo Rollouts, Sealed Secrets) is tight at 4 GB.

**Decision:** Treat **6 GB as the working baseline** and **4 GB as a constrained profile**. Set requests/limits everywhere, use a single-node cluster, keep Prometheus retention at 3 days, and add one component at a time. On 4 GB: prefer port-forward over ingress, sync one environment at a time if needed, and defer all stretch add-ons. 8 GB is recommended for any stretch component.

**Consequences:** Some phases may be blocked until the learner frees memory or upgrades. Resource pressure is treated as a finding, not hidden. Tests must not weaken assertions to fit memory; instead reduce optional scope and record the limitation.

**Verification impact:** Before adding a component, capture `free -h` and `kubectl --context kind-infraforge top nodes` (when available). Any OOMKilled event is recorded in evidence. Resource values are reviewed at Phase 7 and Phase 9 gates. **Implementation note (2026-12-19):** after increasing the WSL2 allocation, WSL2/Docker report 4.80 GiB (4919 MiB), which clears the 4 GiB constrained minimum but remains below the 6 GB working baseline; execute Phase 1 under the constrained profile and revisit the allocation before adding components beyond it. Step 1.3 created the single node under this profile and recorded about 3.6 GiB available after startup; the cluster stays single-node with requests/limits added as components arrive.

---

## ADR-0003: Zero cloud budget and no external dependencies

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The plan must remain free by default; portfolio evidence should be reproducible without billing, domains, or paid services.

**Decision:** No cloud accounts, VPS, managed Kubernetes, paid registry, domain, or TLS requirement in the core lifecycle. CI uses GitHub-hosted runners and GHCR within free/public usage; images are public where practical to avoid pull-secret dependencies.

**Consequences:** Ingress uses HTTP with a local `forge.local` host entry. TLS/cert-manager, cloud DNS, and remote state are stretch goals. GitHub is the only external service; Phase 5 requires a GitHub remote and `gh` auth.

**Verification impact:** No command in the core plan may require cloud credentials or incur spend. Phase 10 clean-room bring-up runs with local tools plus GitHub.

---

## ADR-0004: Monorepo with a minimal status page

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The learner chose a monorepo plus a minimal status page. The handoff forbids scope creep into a product frontend.

**Decision:** Use one repository with `platform/`, `workloads/`, `charts/`, `gitops/`, `infra/`, `scripts/`, `load/`, and `docs/`. The `forge-api` root endpoint `/` serves a static, dependency-free HTML status page showing version and links to `/healthz`, `/readyz`, `/version`, and `/metrics`. No separate frontend service or JavaScript build pipeline.

**Consequences:** Fewer moving parts and lower memory use. The status page is intentionally plain; styling/UX work is not a priority. Any separate UI requires a new ADR.

**Verification impact:** Phase 1 checks `/` contains status page content; Phase 3 serves it through ingress.

---

## ADR-0005: Reference workload `forge-api`

**Status:** Accepted (Go 1.27.5 confirmed at Step 1.5)
**Date:** 2026-12-18

**Context:** A minimal, replaceable HTTP service is needed to exercise the platform. It must expose health, readiness, metrics, and a smoke target without becoming a product.

**Decision:** Implement `forge-api` as a small Go HTTP service with:
- `GET /` — static status page
- `GET /version` — version/commit JSON
- `GET /healthz` — liveness (no dependencies)
- `GET /readyz` — readiness
- `GET /metrics` — Prometheus metrics
- `POST /chaos` — test-only fault injection for error/latency, enabled only when `CHAOS_ENABLED=true`; disabled in `prod` values.

Stateless by default. Go was chosen provisionally for a small static binary and low memory footprint; Step 1.5 confirmed Go 1.27.5 (pinned in `scripts/versions.env`).

**Consequences:** The workload doubles as a deterministic test fixture for SLO and canary steps. The `/chaos` endpoint is a security-sensitive test hook; it must be disabled outside dev/staging and documented. No business features are added.

**Verification impact:** Phase 1 unit tests and endpoint smoke checks; Phase 2 image runtime checks; Phase 7/8 failure injection uses `/chaos` with explicit enable/disable checks. **Implementation note (2026-12-21):** Step 1.5 implemented `forge-api` in Go 1.27.5 with the standard-library HTTP server and `github.com/prometheus/client_golang` v1.25.0. The status page is embedded in the binary. `/chaos` is registered only when `CHAOS_ENABLED=true`; when disabled, every method on `/chaos` returns 404. Fault modes (`error`, `latency`, `off`) affect only `GET /`, so `/healthz`, `/readyz`, `/version`, and `/metrics` remain available. No persistent storage or separate frontend was added. **Implementation note (2026-12-24 UTC):** Step 2.3 added `scripts/verify-runtime-security.sh` and proved the running pod in `forge-dev` is non-root (`65532:65532`), read-only, capability-free, `noNewPrivileges`, `RuntimeDefault`/`SCMP_ACT_ERRNO` seccomp, digest-pinned, and shell-free (`/bin/sh`, `/bin/bash`, `/bin/ash` exec probes fail); evidence: `docs/evidence/phase-2/2.3-runtime-security.txt`.

---

## ADR-0006: Single cluster with namespace-based environments

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The handoff asks for `dev`, `staging`, and `prod`-style overlays, but the target is a single local kind cluster on 4–6 GB RAM.

**Decision:** One `kind` cluster hosts three workload namespaces: `forge-dev`, `forge-staging`, and `forge-prod`. Each has its own Helm values overlay and Argo CD Application. Platform services are shared in `argocd`, `observability`, `sealed-secrets`, `argo-rollouts`, and `ingress-nginx`. `forge-prod` is a production-like simulation, not a real production environment.

**Consequences:** No multi-cluster complexity; resource use is bounded by keeping replicas small. On 4 GB, only one environment may be synced at a time while others are validated with `helm template`.

**Verification impact:** Argo CD Applications per environment; PSS/quota labels per namespace; `/chaos` disabled in `prod` values. **Implementation note (2026-12-20):** Step 1.4 seeded `forge-dev` as the first environment namespace with `pod-security.kubernetes.io/{enforce,audit,warn}=restricted` via `platform/namespaces/forge-dev.yaml`; the initial DNS smoke pod ran in `default` to verify service networking without a PSS-compliant workload fixture. ResourceQuota/LimitRange and `forge-staging`/`forge-prod` remain Step 3.1.

---

## ADR-0007: Argo CD app-of-apps with Helm value overlays

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Git must be the source of truth with drift detection, self-healing, and declarative rollback. Argo CD must be able to pull the repository and render the Helm chart, which requires a reachable Git remote (and a repo credential secret if private).

**Decision:** Install Argo CD via Helm (pinned chart, low-resource values). A root Application in `gitops/bootstrap/root-app.yaml` manages Applications in `gitops/apps/`. Workload environments use the Helm chart with `charts/forge-api/environments/<env>/values.yaml` overlays located inside the chart path so Argo CD's Helm source can resolve `helm.valueFiles` without escaping the chart directory. Automated sync, prune, and self-heal are enabled after initial validation. Platform add-ons are managed by Argo CD where practical; bootstrap-only steps remain scripts.

**Consequences:** One control plane; no Flux. App-of-apps avoids manual Application creation. Argo CD itself is bootstrapped outside the root app to avoid a circular dependency. A GitHub remote (`GITOPS_REPO_URL`) is a hard prerequisite for Step 4.2; without it GitOps reconciliation cannot be verified.

**Verification impact:** Phase 4 drift/self-heal test and `git revert` rollback; Phase 6 clean recreate runs bootstrap + root app.

---

## ADR-0008: GHCR digest promotion and keyless Cosign

**Status:** Provisional (requires GitHub remote/GHCR)
**Date:** 2026-12-18

**Context:** The supply chain must produce signed, traceable, immutable images without paid services.

**Decision:** Build and push images to GHCR from GitHub Actions. Scan with Trivy (block HIGH/CRITICAL), generate SPDX JSON SBOMs with Syft, sign digests with Cosign keyless OIDC, and publish the immutable digest as a CI artifact. Promotion is human-in-the-loop: `scripts/promote-digest.sh` (run locally with the developer's `gh` auth) opens a PR updating the target environment's digest so required checks run normally on the PR. Pin actions by commit SHA. The deployed manifest uses the image digest, never a tag.

**Consequences:** Requires a GitHub repository, GHCR package permissions, and `id-token: write` for signing. Public repo/package keeps Argo CD pull simple. If the repo must be private, a sealed pull secret is required.

**Verification impact:** Phase 5 `cosign verify`, Trivy gate, and digest traceability record; Phase 8 rolls out only signed digests.

---

## ADR-0009: Sealed Secrets for local secret management

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Secrets must not be committed in plaintext, and a cloud secret manager/Vault is out of scope and adds cost/resource overhead.

**Decision:** Use Bitnami Sealed Secrets in `sealed-secrets` for the core workflow. Seal `Secret` manifests with `kubeseal`; commit only `SealedSecret` resources. Back up the controller's sealing key outside Git in an encrypted location and document the recovery procedure. Vault/External Secrets Operator is a stretch goal.

**Consequences:** The sealing key is a critical stateful boundary; losing it prevents decrypting existing sealed secrets. Rotating the key requires re-sealing. The key backup is an operational action, not a Git artifact.

**Verification impact:** Phase 4 verifies a sealed secret decrypts in-cluster; Phase 9/RUNBOOK verifies key backup/restore procedure. `git grep` checks no plaintext secret paths are committed.

---

## ADR-0010: Observability-lite Prometheus/Grafana stack

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Observability is required before canary analysis and chaos/load, but the host has 4–6 GB RAM.

**Decision:** Install `kube-prometheus-stack` (pinned chart) with a reduced profile: Prometheus retention 3 days, capped requests/limits, Grafana and Alertmanager enabled, node-exporter and kube-state-metrics enabled, default heavy dashboards/rules pruned. Add metrics-server for HPA. Alertmanager routes to a local receiver (webhook/log or `amtool`-verifiable local route); external Slack/PagerDuty is stretch. Loki/Tempo/OpenTelemetry are stretch goals (8 GB+).

**Consequences:** Core observability is metrics + alerts + dashboards; log correlation is limited to `kubectl --context kind-infraforge logs`/`stern`. Alert routing is local-only; runbooks are verified via Alertmanager/Prometheus state rather than external notifications.

**Verification impact:** Phase 7 targets UP; `promtool check rules`; alert fired and resolved; evidence includes query results, not just screenshots.

---

## ADR-0011: Argo Rollouts canary with Prometheus analysis

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The handoff requires a canary evaluated using measured error rate and latency, with automatic rollback of an unhealthy release.

**Decision:** Use Argo Rollouts (pinned Helm chart) for `forge-api` with a canary strategy. AnalysisTemplates query Prometheus for HTTP error rate and p95 latency over short windows. Healthy releases promote; unhealthy releases abort and roll back automatically. No service mesh or feature-flag service is required; traffic shifting uses Rollouts' native canary.

**Consequences:** Requires Phase 7 metrics to be reliable and labeled by rollout/canary. Short windows keep tests fast but may be noisy; thresholds are explicit and documented in `docs/slo.md`/release docs. Gateway API/ingress integration is limited to what Rollouts supports with ingress-nginx; the core verification uses pod-level canary plus metrics.

**Verification impact:** Phase 8 runs a healthy promotion and an unhealthy rollback; both assert Rollout status and served version.

---

## ADR-0012: OpenTofu for kind and namespaces with local state

**Status:** Provisional (confirm provider behavior at Step 6.2)
**Date:** 2026-12-18

**Context:** The handoff asks for Terraform/OpenTofu for the chosen target. The target is local kind, and cloud backends are out of budget.

**Decision:** Use OpenTofu with a pinned `kind` provider (or a documented `null_resource` + kind CLI fallback if the provider proves unreliable) to create the cluster, and the Kubernetes provider to manage namespaces. Use a local state file excluded from Git; document state backup and destroy/recreate. State encryption is recommended if supported by the pinned OpenTofu version; otherwise restrict access and back up securely. No remote backend in core.

**Consequences:** Local state is acceptable for a single learner but has no team locking; losing state requires import/recreate. `tofu destroy` destroys the local cluster, so guardrails are mandatory. Remote state/cloud backend is stretch.

**Verification impact:** Phase 6 `tofu validate`, `tofu plan` idempotency, destroy/recreate + bootstrap + GitOps reconcile, drift detection.

---

## ADR-0013: Native reliability tooling before Velero/Chaos Mesh

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Reliability exercises must work on 4–6 GB and avoid heavy controllers while still proving backup/restore, failure recovery, load/HPA, and incident response.

**Decision:** Core reliability uses:
- A tiny PVC demo (`data-demo` namespace) with `local-path` storage, backed up by a scripted tar/copy to the host with checksums and restored into a fresh PVC.
- Native failure injection: pod deletion, readiness failure, controlled rollout failure, and optional single-node drain with explicit recovery.
- k6 running on the host for load, metrics-server + HPA for autoscaling.
- An incident simulation with a dated postmortem, MTTR measurement, and one implemented/verified improvement.

Velero and Chaos Mesh are stretch goals (8 GB+). Git configuration is backed up by the Git remote; sealed-secrets key backup is documented separately.

**Consequences:** Backup is not a full cluster backup; the README/RELIABILITY docs must state that limitation. Local-path PV data lives on the node; host disk loss is not covered by the in-cluster copy. RPO/RTO are defined for the exercise, not claimed as enterprise guarantees.

**Verification impact:** Phase 9 restore checksum, repeated chaos, k6/HPA observation, postmortem action item verified.

---

## ADR-0014: Version pinning and no `latest` tags

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Mutable tags undermine reproducibility, traceability, and the portfolio claim that the same artifact is promoted across environments.

**Decision:** No `latest` anywhere. Pin CLI tools in `scripts/versions.env`, kind node image by digest/tag, container base images by digest, Helm charts by exact version, GitHub Actions by full SHA, OpenTofu providers by version, and Go dependencies via `go.mod`/`go.sum`. Deployed images use digests. Renovation is explicit via PRs (Dependabot core), not floating tags.

**Consequences:** Upgrades require deliberate PRs; some setup steps have more verbose commands. Version bumps are tracked and verified. `scripts/check-no-latest.sh` enforces the rule in CI and locally.

**Verification impact:** Phase 2/5 `scripts/check-no-latest.sh`; `cosign verify` on digests; `helm template` output inspected for tags. Step 1.2 implementation (2026-12-19): `scripts/versions.env` pins the core CLI toolchain, Go, and the `kindest/node` image digest; `scripts/verify-tools.sh --strict` fails closed on missing/mismatched versions or a non-digest-pinned node image. Step 2.1 implementation (2026-12-23 UTC): `scripts/versions.env` pins `GO_BUILDER_IMAGE` (`golang:1.27.5@sha256:3e9fdd83…f6d1a`) and `RUNTIME_BASE_IMAGE` (`gcr.io/distroless/static-debian13:nonroot@sha256:8ce6dd87…79b5`); `workloads/forge-api/Dockerfile` mirrors those defaults by digest, and both `scripts/verify-tools.sh --strict` and `scripts/build-image.sh` fail on pin or Dockerfile drift. The distroless runtime has no shell, runs as `65532:65532`, and uses `CMD` (the binary takes no CLI args) so direct command probes fail fast when `/bin/sh` is absent. The deployed digest is captured and promoted in Step 2.2. Step 2.2 implementation (2026-12-24 UTC): `scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt` built `forge-api:0.2.0` once and captured image-index digest `sha256:74578c79717320c436409fe3d27ca88aadf71522e5e071d22a838110495fec98`; `workloads/forge-api/deploy/raw/deployment.yaml` is pinned to `forge-api@sha256:74578c79…fec98` (version labels `0.2.0`), and live Deployment image plus pod `imageID` were verified in `forge-dev`. Local kind load required registering the already-loaded tag under its digest name in node containerd (`RUNBOOK.md` §5.1) because no registry pull is in the path. Evidence: `docs/evidence/phase-2/2.2-digest.txt`. Step 2.4 implementation (2026-12-24 UTC): `scripts/versions.env` pins `TRIVY_VERSION="v0.77.0"` (checksum-verified `trivy_0.77.0_Linux-64bit.tar.gz`); `scripts/verify-tools.sh --strict` checks it; and `scripts/scan-image.sh` refuses `:latest`/untagged/invalid-digest refs, scans only the local Docker image with HIGH/CRITICAL `--exit-code 1` and no ignore rules, and exits non-zero on findings/errors. Baseline on `forge-api:0.2.0`: 23,282,679 bytes, 14 layers, 0 HIGH/CRITICAL findings (Trivy DB version 2, UpdatedAt 2026-12-24 19:11:03 UTC); evidence: `docs/evidence/phase-2/2.4-image-size.txt`, `docs/evidence/phase-2/2.4-trivy.txt`.

---

## ADR-0015: 16-week cadence at 5–8 hours/week

**Status:** Accepted
**Date:** 2026-12-18

**Context:** The learner has 5–8 hours/week. The handoff contains ten phases with different sizes.

**Decision:** Spread the core phases over ~16 weeks with the timeboxes in `ROADMAP.md`. Each week produces at least one verified artifact or evidence entry. If a phase slips, shrink stretch scope first, then split steps; do not skip verification or exit criteria.

**Consequences:** Some weeks are documentation/evidence heavy. Phase 7/9 may need extra time on 4 GB. The roadmap is a guide, not a deadline; phase gates matter more than dates.

**Verification impact:** Each phase ends with `verify-phase-N.sh` (when applicable), evidence, and a tag `phase-N-baseline`.

---

## ADR-0016: Dependabot for dependency automation

**Status:** Accepted
**Date:** 2026-12-18

**Context:** Dependency updates should be automated without adding a hosted app or paid service.

**Decision:** Use GitHub Dependabot for Go modules, GitHub Actions, and Docker base images. Renovate is a stretch option if Helm chart dependency coverage is needed. Dependabot PRs go through the same CI/security gates as human PRs.

**Consequences:** Dependabot cannot update Helm chart versions in values files automatically; those remain manual PRs with digest/chart version checks. Action updates arrive as SHA bumps with version comments.

**Verification impact:** Phase 5 checks `.github/dependabot.yml` presence and that Dependabot PRs cannot bypass required checks.

---

## Superseding an ADR

Create a new ADR with the next number, set the old ADR status to `Superseded by ADR-XXXX`, and update the index. Never delete decision history.
