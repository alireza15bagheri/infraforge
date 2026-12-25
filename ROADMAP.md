# InfraForge Roadmap

**Status:** Implementation in progress — Phase 1 complete (2026-12-23 local / 2026-12-22 UTC); Phase 2 in progress (Steps 2.1–2.4 verified 2026-12-25 local / 2026-12-23–24 UTC).
**Horizon:** ~16 weeks at 5–8 hours/week (80–128 focused hours).
**Target:** Local `kind` cluster, Linux host with 4–6 GB RAM, $0/month.

## How to read this roadmap

- Phases follow the maturity path in the project handoff: **understand the runtime → package → orchestrate → deliver → secure the supply chain → codify infrastructure → measure → release safely → survive failure → present**.
- The phase order is a dependency order, not a difficulty ranking.
- Exit criteria are gates. A phase is not complete because files exist; it is complete when the verification commands in [`docs/EXECUTION_PLAN.md`](docs/EXECUTION_PLAN.md) pass and evidence is recorded.
- Optional/advanced capabilities are listed under **Stretch goals** and never block the core lifecycle.
- Every phase ends with a working artifact, exact verification commands, a short written reflection/ADR update, and updated documentation.

## Locked constraints

| Constraint | Value | Consequence for the roadmap |
|------------|-------|-----------------------------|
| OS | Linux (Debian/Ubuntu or RHEL family; exact distro recorded in Phase 1); Windows via WSL2 | Bash-first commands; no distro-specific assumptions baked into manifests. |
| RAM | 4–6 GB total | 6 GB is the working baseline. Phase 7+ assumes 6 GB. On 4 GB, use the constrained profile and defer stretch add-ons. |
| Cost | $0/month | Local `kind` only; no cloud accounts, domain, or TLS in core phases. |
| Target | Local `kind` cluster named `infraforge` | One cluster; `dev`/`staging`/`prod` are namespaces/overlays, not separate clusters. |
| Time | 5–8 hrs/week, ~16 weeks | 1–2 week phase timeboxes; small, verifiable steps. |
| Repo | Monorepo + minimal status page | `workloads/forge-api` serves `/` status page; no separate frontend service. |
| CI/registry | GitHub Actions + GHCR | Requires a GitHub remote and `gh` auth before Phase 5; public repo/package avoids pull-secret complexity. |

See [`docs/DECISIONS.md`](docs/DECISIONS.md) for the ADRs behind these defaults.

## Phase map

| Phase | Scope | Depends on | Timebox | Exit gate |
|-------|-------|------------|---------|-----------|
| 1 | Orientation and environment baseline | — | Weeks 1–2 | `kind` cluster up; `forge-api` runs from raw manifests; port-forward smoke test passes; setup documented. |
| 2 | Container and image discipline | 1 | Week 3 | Hardened image runs with non-root/read-only settings; digest recorded; no `latest`; size/vulnerability baseline documented. |
| 3 | Kubernetes fundamentals and packaging | 1–2 | Weeks 4–5 | Pod recreation works; readiness failure removes endpoints; resources/probes/PSS applied; clean-cluster Helm install passes. |
| 4 | GitOps delivery | 3 | Weeks 6–7 | Git change updates cluster without manual apply; manual drift self-heals; `git revert` rollback verified; Sealed Secrets works. |
| 5 | CI and software supply-chain security | 4 | Weeks 8–9 | CI tests, scans, generates SBOM, signs image, and promotes an immutable digest; violating image is blocked; traceability recorded. |
| 6 | Infrastructure as Code | 4 | Week 10 | Cluster/namespaces provisioned from OpenTofu; destroy/recreate + bootstrap + GitOps reconcile works from documented steps. |
| 7 | Observability and SRE foundations | 5–6 | Weeks 11–12 | Metrics scraped; dashboards explain health; SLI/SLO + error budget documented; deliberate failure fires expected alert and runbook action. |
| 8 | Progressive delivery and automated rollback | 7 | Week 13 | Healthy canary promotes; unhealthy canary fails analysis and rolls back automatically; both recorded. |
| 9 | Reliability engineering | 7–8 | Weeks 14–15 | PVC backup/restore succeeds; chaos/load/HPA evidence exists; postmortem with MTTR and one implemented improvement. |
| 10 | Platform polish and portfolio packaging | 1–9 | Week 16 | Clean-clone bring-up works; Taskfile, architecture diagram, evidence index, cost notes, and README verified. |

## Dependency graph

```text
Phase 1 (cluster + walking skeleton)
  ├─► Phase 2 (image discipline)
  │     └─► Phase 3 (Kubernetes packaging)
  │           └─► Phase 4 (GitOps)
  │                 ├─► Phase 5 (CI + supply chain)
  │                 │     └─► Phase 7 (observability) ──► Phase 8 (canary + analysis)
  │                 └─► Phase 6 (OpenTofu provision/recreate)
  │                                   └─► Phase 7
  └─► Phase 9 (reliability: storage, chaos, load, incident) requires 7+8
Phase 10 requires all core phases.
```

Hard ordering rules:

1. A cluster exists before workload manifests are deployed.
2. A hardened image digest exists before GitOps pins it.
3. Metrics and alerting work before Argo Rollouts analysis references them.
4. Observability is in place before chaos and load drills.
5. Persistent storage and a backup procedure exist before restore testing.
6. GitOps and CI exist before canary promotion is considered a release.

## Phase details

### Phase 1 — Orientation and environment baseline

- **Status:** Complete (2026-12-23 local / 2026-12-22 UTC). Steps 1.1–1.7 verified in WSL2 Ubuntu 26.04; `scripts/verify-phase-1.sh` passed (`verify_phase_1=passed`) and the baseline is tagged `phase-1-baseline`. Evidence is indexed in [`docs/evidence/README.md`](docs/evidence/README.md) and the gate record is [`docs/evidence/phase-1/1.7-phase-1-verify.txt`](docs/evidence/phase-1/1.7-phase-1-verify.txt).
- **Learning objectives:** control plane vs. data plane; desired state; platform layers (host → cluster → workload → delivery → observability); local workflow.
- **Scope:** record host/tool versions; create a pinned single-node `kind` cluster; build the minimal `forge-api` walking skeleton; deploy raw manifests; smoke-test through `kubectl --context kind-infraforge port-forward`.
- **Artifacts:** `docs/TOOLS.md`, `scripts/verify-tools.sh`, `scripts/versions.env`, `platform/kind/kind-config.yaml`, `workloads/forge-api/` source + basic Dockerfile, `workloads/forge-api/deploy/raw/`, Phase 1 evidence.
- **Exit criteria:** `kubectl --context kind-infraforge get nodes` shows Ready; `forge-api` becomes Ready; `/healthz`, `/readyz`, and `/` respond through port-forward; setup is documented and repeatable.
- **Pitfalls:** Docker daemon not running; port 80/443 already bound; kind node image drifting; missing `jq`/`yq`; WSL2 memory not visible to Docker.
- **Reflection/ADR updates:** host baseline and resource profile (ADR-0002), kind-only target (ADR-0001), workload contract (ADR-0005).

### Phase 2 — Container and image discipline

- **Learning objectives:** build once/promote digest; multi-stage builds; non-root; read-only root filesystem; image layers and size; `.dockerignore`; digest vs. tag; vulnerability baseline.
- **Scope:** harden the Dockerfile with pinned base images, static Go binary, distroless runtime, OCI labels; validate runtime security; scan locally; record digest and size.
- **Artifacts:** `workloads/forge-api/Dockerfile`, `.dockerignore`, `scripts/build-image.sh`, `scripts/scan-image.sh`, `docs/IMAGE.md`, Phase 2 evidence.
- **Exit criteria:** same image digest runs locally and in `kind`; container runs non-root without a shell; read-only rootfs works; no workload manifest uses `latest`; size and vulnerability baseline recorded.
- **Pitfalls:** distroless has no shell (debug with ephemeral debug containers); Go CGO/static linking; writable paths needed by the app; mutable base tags.
- **Reflection/ADR updates:** base-image and pinning policy (ADR-0014); image contract in `docs/IMAGE.md`.

### Phase 3 — Kubernetes fundamentals and packaging

- **Learning objectives:** Deployments, Services, Ingress, ConfigMaps, Secrets, PVCs, probes, requests/limits, securityContext, Pod Security Standards, namespaces, labels/selectors.
- **Scope:** create environment namespaces with restricted PSS; deploy `forge-api` with probes/resources/security settings; add ingress; convert raw manifests to a Helm chart with per-environment values; run resilience tests.
- **Artifacts:** `platform/namespaces/`, `platform/policies/`, `platform/ingress/`, `charts/forge-api/`, `charts/forge-api/environments/*/values.yaml`, Phase 3 evidence.
- **Exit criteria:** deleted pod is recreated; an invalid readiness path removes endpoints and fails rollout; requests/limits applied; `helm upgrade --install` works in a clean namespace; HTTP works through ingress.
- **Pitfalls:** readiness probe pointing at liveness; missing resource requests causing scheduling issues; PSS rejecting pods; ingress host/port mapping; Helm values diverging from raw manifests.
- **Reflection/ADR updates:** PSS profile, ingress choice, Helm vs. raw manifest boundary.

### Phase 4 — GitOps delivery

- **Learning objectives:** pull vs. push delivery; reconciliation; drift detection; self-healing; sync waves; environment overlays; declarative rollback; sealed secrets.
- **Scope:** install Argo CD with a low-resource profile; create app-of-apps; manage `forge-dev`, `forge-staging`, and `forge-prod` from Git; demonstrate drift and self-heal; demonstrate `git revert` rollback; install Sealed Secrets and seal one demo secret.
- **Artifacts:** `platform/argocd/`, `gitops/bootstrap/root-app.yaml`, `gitops/apps/`, `platform/sealed-secrets/`, sealed secret manifests, `docs/GITOPS.md`, Phase 4 evidence.
- **Exit criteria:** changing a version/config in Git updates the cluster without `kubectl apply`; a manual edit is reverted by self-heal; `git revert` restores the previous state; no plaintext secret is committed.
- **Pitfalls:** Argo CD managing its own namespace; repo access/auth; wrong sync wave ordering; self-heal masking a manual test; sealed-secret key backup.
- **Reflection/ADR updates:** Argo CD app-of-apps (ADR-0007), single-cluster environments (ADR-0006), Sealed Secrets (ADR-0009).

### Phase 5 — CI and software supply-chain security

- **Learning objectives:** shift-left security; SBOMs; image/dependency scanning; signing and attestations; provenance; dependency automation; least-privilege CI; branch protection.
- **Scope:** GitHub Actions workflow for lint/test/build; Trivy scan; Syft SBOM; Cosign keyless signing; push to GHCR; open a PR updating the GitOps digest; block policy violations; Dependabot; traceability record.
- **Artifacts:** `.github/workflows/ci.yaml`, `.github/dependabot.yml`, `scripts/check-no-latest.sh`, `scripts/verify-signature.sh`, `docs/CI.md`, Phase 5 evidence.
- **Exit criteria:** an image violating policy is blocked before deployment; deployed digest traces to commit + CI run; signature verification is repeatable; `latest` is rejected.
- **Pitfalls:** missing `id-token: write`/`packages: write`; GHCR package visibility; action tag drift (pin SHAs); fork PR secrets; branch protection blocking the promotion PR.
- **Reflection/ADR updates:** GHCR/Cosign (ADR-0008), Dependabot (ADR-0016), pinning policy (ADR-0014).

### Phase 6 — Infrastructure as Code

- **Learning objectives:** declarative provisioning; state and locking trade-offs; modules; variables; plan/apply review; drift detection; import/lifecycle; cost awareness.
- **Scope:** OpenTofu code for the `kind` cluster and namespaces; local state with documented backup; provision from code; destroy/recreate; bootstrap + GitOps reconcile; drift exercise.
- **Artifacts:** `infra/modules/`, `infra/envs/local/`, `docs/IAC.md`, `scripts/bootstrap.sh`, `scripts/destroy.sh`, Phase 6 evidence.
- **Exit criteria:** cluster/namespaces provision from code and are idempotent; destroy/recreate followed by documented bootstrap yields a GitOps-reconciled workload; drift is detected.
- **Pitfalls:** community provider behavior; local state loss; kubeconfig context races; destroying the wrong cluster; secrets in state.
- **Reflection/ADR updates:** OpenTofu + local state (ADR-0012), state backup and destroy guardrails.

### Phase 7 — Observability and SRE foundations

- **Learning objectives:** metrics vs. logs vs. traces; golden signals; dashboards; SLIs/SLOs; error budgets; burn-rate alerting; actionable alerts; on-call runbooks.
- **Scope:** install metrics-server and a resource-capped kube-prometheus-stack; scrape `forge-api`; add dashboards as code; define SLIs/SLOs and error budget; add alert rules and local Alertmanager routing; perform a controlled failure and follow the runbook.
- **Artifacts:** `platform/observability/`, dashboards/*.json, rules/*.yaml, `docs/slo.md`, updated `docs/RUNBOOK.md`, Phase 7 evidence.
- **Exit criteria:** Prometheus targets are UP; dashboards show traffic/errors/latency/resources; at least one SLI/SLO with error budget is documented; deliberate failure fires the expected alert and runbook action.
- **Pitfalls:** memory pressure on 4 GB; ServiceMonitor label mismatch; high-cardinality labels; alerts without runbook actions; retention too long.
- **Reflection/ADR updates:** observability-lite profile (ADR-0010), SLO targets and error-budget policy.

### Phase 8 — Progressive delivery and automated rollback

- **Learning objectives:** rolling updates vs. blue/green vs. canary; traffic shifting; analysis templates; automated promotion/rollback; release health criteria.
- **Scope:** install Argo Rollouts; convert `forge-api` to a Canary Rollout; create Prometheus-backed AnalysisTemplates for error rate and p95 latency; test healthy promotion and unhealthy rollback.
- **Artifacts:** `platform/rollouts/`, Rollout + AnalysisTemplate chart templates, `scripts/test-canary-*.sh`, Phase 8 evidence.
- **Exit criteria:** healthy version reaches 100%; deliberately unhealthy version fails analysis and rolls back automatically; both outcomes recorded with release/rollback procedure.
- **Pitfalls:** analysis query returning no data (treated as success/failure by policy); too-short analysis window; canary traffic not reaching new pods; Argo CD self-heal and Rollout abort interaction.
- **Reflection/ADR updates:** Argo Rollouts (ADR-0011); release policy and rollback criteria.

### Phase 9 — Reliability engineering

- **Learning objectives:** RPO/RTO; backup/restore; persistent-volume recovery; chaos engineering; load testing; capacity planning; autoscaling; incident command; postmortems; MTTR.
- **Scope:** define backup scope/RPO/RTO; add a small PVC demo and backup/restore scripts; run pod/readiness chaos; run k6 load test and HPA; simulate an incident, write a postmortem, implement and verify one improvement.
- **Artifacts:** `docs/RELIABILITY.md`, `platform/data-demo/`, `gitops/apps/data-demo.yaml`, backup/restore scripts, `load/k6/forge-api-smoke.js`, chart HPA template + environment values, postmortem, Phase 9 evidence.
- **Exit criteria:** documented restore succeeds into a fresh PVC; autoscaling under load is demonstrated; postmortem identifies a concrete improvement that is implemented and verified; MTTR measured.
- **Pitfalls:** single-node drain affects everything; local-path PV is node-local; k6 load overwhelming 4 GB; HPA without metrics-server; backup stored only on the same failed disk (document limitation).
- **Reflection/ADR updates:** native reliability tooling vs. Velero/Chaos Mesh stretch (ADR-0013); RPO/RTO and MTTR definitions.

### Phase 10 — Platform polish and portfolio packaging

- **Learning objectives:** developer experience; documentation as a product; ADRs; operational evidence; reproducibility; communicating trade-offs.
- **Scope:** Taskfile entry points; architecture and bring-up guide; evidence index; clean-clone verification; README polish; cost notes; final tag and stretch backlog.
- **Artifacts:** `Taskfile.yml`, `docs/DEMO.md`, `docs/COST.md`, `docs/evidence/ENVIRONMENT.md`, updated README/ARCHITECTURE/DECISIONS/ROADMAP, Phase 10 evidence, annotated `v1.0.0` tag.
- **Exit criteria:** a reviewer can understand the architecture quickly, bring the platform up from a clean clone by following the docs, and verify key claims from commands and evidence.
- **Pitfalls:** docs drift from scripts; hidden host prerequisites; evidence with missing commit SHA; cleanup commands that delete the wrong cluster.
- **Reflection/ADR updates:** final ADR pass; cost notes; portfolio narrative and verified outcomes.

## Definition of done for every phase

1. **Working artifact** committed to Git (no untracked local-only files required to reproduce).
2. **Exact verification commands** pass from a clean shell and are recorded in `docs/EXECUTION_PLAN.md`.
3. **Evidence** captured under `docs/evidence/<phase>/` with commit SHA, environment, timestamp, command, and observed result.
4. **Failure/rollback** path is documented and safe to repeat.
5. **Documentation updated:** relevant runbook, architecture/ADR, CHANGELOG, and README status.
6. **Reflection:** short note on what worked, what failed, and what changed in the next phase.
7. **No regression** to earlier phase verification scripts.

## Resource gates (4 GB vs. 6 GB)

| Profile | Assumed host RAM | Allowed core scope | Deferred |
|---------|------------------|--------------------|----------|
| **6 GB baseline** | 6 GB | Full core lifecycle: kind, Argo CD, helm/ingress, metrics-server, reduced kube-prometheus-stack, Argo Rollouts, Sealed Secrets. | Stretch add-ons (Loki, Tempo, Velero, Chaos Mesh, mesh, Vault). |
| **4 GB constrained** | 4 GB | Phases 1–6; Phase 7 with reduced retention/resources and ingress disabled if needed; Phase 8 canary with short analysis windows; Phase 9 striped-down load tests. | Ingress (use port-forward), staging/prod overlays may be validated via `helm template` but only one env synced at a time; all stretch add-ons. |
| **8 GB+** | 8 GB+ | Core plus optional Loki/Tempo/Velero/Chaos Mesh in one-at-a-time experiments. | Still no cloud/multi-cluster in core. |

If memory pressure appears (OOMKilled pods, node NotReady, Docker daemon stalls), stop adding components, record the observation, and drop to the constrained profile rather than weakening verification.

## Non-goals (explicit)

- No feature-rich business application, product UI, billing, accounts, or multi-tenancy.
- No cloud, VPS, managed Kubernetes, paid services, or domain purchase in the core roadmap.
- No service mesh, Vault, multi-cluster, external job store, or advanced telemetry as blocking steps.
- No "clickops" state that cannot be recreated from Git and documented commands.
- No certification-first work without working artifacts.
- No manual-only verification; dashboards and screenshots are supporting evidence, not the test.

## Stretch goals (non-blocking)

Each stretch goal requires an ADR, a resource estimate, and must not break the core bring-up.

| Stretch | Trigger | Notes |
|---------|---------|-------|
| Optional VPS + k3s target | After Phase 10, if budget and interest exist | Keep local `kind` as the default; document cost and teardown. |
| Loki + Grafana log correlation | Host ≥ 8 GB and core Phase 7 stable | Resource-heavy; start with short retention. |
| Tempo / OpenTelemetry traces | Host ≥ 8 GB and core Phase 7 stable | Requires workload instrumentation; keep optional. |
| Velero backup/restore | Host ≥ 8 GB | Needs object storage (local MinIO or external, cost check). |
| Chaos Mesh | Host ≥ 8 GB | Native chaos steps are core; Chaos Mesh adds controllers/CRDs. |
| Service mesh (Linkerd/Istio) | Core complete | Not needed for canary; adds memory and complexity. |
| Vault / External Secrets Operator | Core complete | Sealed Secrets already covers the local secret workflow. |
| Multi-cluster / cluster API | Core complete | Not aligned with $0/local-first default. |
| External job store | Only if a real job workflow appears | No current requirement. |
| Renovate | If Dependabot coverage proves insufficient for Helm | Requires GitHub App setup. |
| cert-manager + local TLS | If ingress/TLS becomes a core requirement | Self-signed local CA; not needed for HTTP core. |
| Calico/NetworkPolicy enforcement | If network policy enforcement becomes a core demo | kind's default CNI does not guarantee enforcement; document before claiming. |
| Full SLSA provenance / SBOM attestation | After core Cosign signing works | Add attestations without weakening the core gate. |
| Multi-arch images | If an ARM host enters the picture | Keep amd64 local build reproducible first. |

## Portfolio narrative

By the end, a reviewer can inspect:

| Artifact | Skill demonstrated |
|----------|--------------------|
| `platform/kind`, `infra/`, `scripts/bootstrap.sh` | Declarative local infrastructure, reproducible provisioning, safe destroy/recreate. |
| `workloads/forge-api/Dockerfile`, `docs/IMAGE.md` | Immutable, minimal, non-root container packaging and digest discipline. |
| `charts/forge-api/`, `gitops/` | Kubernetes workload configuration, Helm packaging, GitOps reconciliation, drift correction. |
| `.github/workflows/ci.yaml`, `docs/CI.md` | CI pipeline, vulnerability gates, SBOM, keyless signing, digest promotion, traceability. |
| `platform/observability/`, `docs/slo.md` | Metrics, dashboards, SLI/SLO design, error budgets, actionable alerts. |
| Rollout/AnalysisTemplate manifests, Phase 8 evidence | Progressive delivery and automatic rollback based on measured health. |
| `docs/RELIABILITY.md`, backup/restore scripts, postmortems | RPO/RTO thinking, chaos/load testing, incident response, MTTR, continuous improvement. |
| `README.md`, `docs/ARCHITECTURE.md`, `docs/DECISIONS.md`, `docs/RUNBOOK.md` | Communication, trade-offs, operational readiness, and reviewability. |

Measurable outcomes the portfolio should claim only when evidenced:

- Reproducible bring-up from a clean clone (timed clean-room run).
- Secure image promotion: commit → CI run → signed digest → GitOps PR → Argo CD sync.
- SLO behavior: error budget defined; alert fires on burn; runbook action restores service.
- Automated rollback: unhealthy canary aborts without manual `kubectl` intervention.
- Recovery: documented RTO from backup/restore and cluster recreate; measured MTTR from incident simulation.

## Top risks and mitigations

| Risk | Likelihood | Impact | Mitigation |
|------|------------|--------|------------|
| 4 GB host OOMs with full stack | High | Blocks Phases 7–9 | 6 GB baseline; constrained profile; resource requests/limits; add one component at a time; record OOM evidence. |
| `kind` provider/OpenTofu friction | Medium | Delays Phase 6 | Pin provider; fallback documented `null_resource` + `kind` CLI; keep state backup. |
| CI/GHCR requires GitHub remote | Medium | Blocks Phase 5 | Set up remote and `gh` auth before Phase 5; public repo/package; local build remains testable. |
| Argo CD/self-heal interferes with failure tests | Medium | Flaky tests | Use runtime chaos hooks or disable self-heal briefly; document in runbook; prefer Git changes for rollback. |
| Single-node cluster is a single failure domain | High | Limits HA claims | State clearly it is a learning/portfolio environment; demonstrate recovery, not HA. |
| Evidence rot / stale docs | Medium | Weak portfolio | Evidence includes commit SHA; Phase 10 clean-room verification; update CHANGELOG/README each phase. |
| Scope creep into app features | Medium | Delays platform work | AGENTS guardrails; `/chaos` is a test hook only; disable in prod overlay. |

## Immediate next actions

Start with Step 1.1 in [`docs/EXECUTION_PLAN.md`](docs/EXECUTION_PLAN.md), then 1.2 and 1.3. Do not start Phase 2 until the Phase 1 exit criteria pass.

