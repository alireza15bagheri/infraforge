# Architecture

**Status:** Planning baseline (2026-12-18); Phase 1 implementation in progress (Steps 1.1–1.6 verified; the workload contract is documented below).
**Scope:** Target architecture for the local-first `kind` platform. Implementation arrives phase by phase per [`ROADMAP.md`](../ROADMAP.md) and [`EXECUTION_PLAN.md`](EXECUTION_PLAN.md).

## 1. Design principles

- **Local-first, free by default.** Everything core runs on one Linux host with 4–6 GB RAM and $0 recurring cost.
- **Git is the source of truth.** Argo CD reconciles cluster state from Git; bootstrap scripts are the only imperative path.
- **Immutable artifacts.** Images are built once, scanned, SBOM'd, signed, and promoted by digest.
- **Smallest useful component.** One reference workload, one cluster, one observability stack, one canary controller.
- **Prove it, don't assert it.** Every capability has an exact verification command and captured evidence.
- **Recovery over high availability.** A single-node `kind` cluster is a learning environment; the goal is repeatable rebuild and restore, not five-nines claims.

## 2. Layer model

```text
┌──────────────────────────────────────────────────────────────────────────────┐
│ L7  Portfolio & Operations                                                   │
│     README, ROADMAP, ADRs, runbooks, postmortems, evidence, clean-room guide │
├──────────────────────────────────────────────────────────────────────────────┤
│ L6  Observability & SRE                                                      │
│     Prometheus · Grafana · Alertmanager · metrics-server · SLI/SLO rules    │
│     dashboards as code · runbook actions · incident/MTTR records             │
├──────────────────────────────────────────────────────────────────────────────┤
│ L5  Progressive Delivery & Reliability                                       │
│     Argo Rollouts canary + AnalysisTemplates · k6 load · HPA · PVC backup    │
│     native chaos · postmortem-driven improvement                             │
├──────────────────────────────────────────────────────────────────────────────┤
│ L4  GitOps & Supply Chain                                                    │
│     GitHub Actions → Trivy / Syft / Cosign → GHCR digest → GitOps PR         │
│     Argo CD app-of-apps → forge-dev / forge-staging / forge-prod             │
│     Sealed Secrets · Dependabot · branch protection                          │
├──────────────────────────────────────────────────────────────────────────────┤
│ L3  Workload                                                                 │
│     forge-api (Go): / status page, /version, /healthz, /readyz, /metrics    │
│     guarded POST /chaos (dev/staging only) · Helm chart · PSS restricted    │
├──────────────────────────────────────────────────────────────────────────────┤
│ L2  Cluster Platform (kind)                                                  │
│     single control-plane node · namespaces · RBAC · quotas/limit ranges      │
│     ingress-nginx · local-path storage · Pod Security Standards              │
├──────────────────────────────────────────────────────────────────────────────┤
│ L1  Host & Infrastructure                                                    │
│     Linux (Debian/Ubuntu or RHEL family) · Docker Engine · kind · OpenTofu   │
│     pinned CLI tools · local-path PVs on host disk · 4–6 GB RAM budget       │
└──────────────────────────────────────────────────────────────────────────────┘
```

### Component responsibilities

| Layer | Component | Responsibility | Core/Stretch | Introduced |
|-------|-----------|----------------|--------------|------------|
| Host | Docker Engine | Container runtime and image store for kind node | Core | Phase 1 |
| Host | `kind` | Single-node Kubernetes cluster `infraforge` | Core | Phase 1 |
| Host | OpenTofu | Provision kind cluster + namespaces, state tracking | Core | Phase 6 |
| Cluster | namespaces/quotas/PSS | Environment isolation and guardrails | Core | Phase 3 |
| Cluster | ingress-nginx | HTTP routing for `forge.local` on port 80 | Core (gated on 4 GB) | Phase 3 |
| Cluster | local-path storage | Default PVC provisioner bundled with kind | Core for Phase 9 demo | Phase 9 |
| Platform | Argo CD | GitOps reconciliation, drift detection, self-heal, rollback | Core | Phase 4 |
| Platform | Sealed Secrets | Decrypt committed `SealedSecret` resources | Core | Phase 4 |
| Platform | metrics-server | Resource metrics for `kubectl top` and HPA | Core | Phase 7 |
| Platform | kube-prometheus-stack | Prometheus, Grafana, Alertmanager, node-exporter, kube-state-metrics | Core (reduced profile) | Phase 7 |
| Platform | Argo Rollouts | Canary promotion and automatic rollback | Core | Phase 8 |
| Workload | `forge-api` | Minimal HTTP service / test fixture | Core | Phase 1 |
| Workload | status page | Static page at `/` showing version and endpoint links | Core | Phase 1 |
| Delivery | GitHub Actions | Test, scan, SBOM, sign, publish digest, open GitOps PR | Core | Phase 5 |
| Delivery | GHCR | Immutable image registry | Core | Phase 5 |
| Delivery | Cosign/Syft/Trivy | Signing, SBOM, vulnerability gate | Core | Phase 5 |
| Reliability | k6 | Host-side load generator | Core | Phase 7/9 |
| Reliability | HPA | Scale `forge-api` on CPU | Core | Phase 9 |
| Stretch | Loki, Tempo/OTel, Velero, Chaos Mesh, mesh, Vault, multi-cluster | Advanced capabilities | Stretch | Post-core |

### Workload contract (`forge-api`, Step 1.5)

`forge-api` is a stateless Go 1.27.5 HTTP service and the only application workload in the core platform.

| Endpoint | Purpose | Fault behavior |
|----------|---------|----------------|
| `GET /` | Static status page with version/commit and endpoint links | `POST /chaos` can inject 500s or latency; health and readiness are unaffected |
| `GET /version` | Version, commit, build date, and Go version JSON | Never faulted |
| `GET /healthz` | Liveness; no external dependencies | Never faulted |
| `GET /readyz` | Readiness; 503 while shutting down | Never faulted |
| `GET /metrics` | Prometheus exposition (`forge_api_http_requests_total`, `forge_api_http_request_duration_seconds`, `forge_api_build_info`) | Never faulted |
| `POST /chaos` | Test-only fault injection (`mode=error`, `mode=latency`, `mode=off`) | Registered only when `CHAOS_ENABLED=true`; otherwise 404 |

The status page is embedded in the binary, so the runtime image needs no writable filesystem or external assets. The workload is stateless; persistent storage is introduced only for the Phase 9 reliability exercise, isolated from `forge-api`. The raw manifests in `workloads/forge-api/deploy/raw/` target `forge-dev` and set PSS `restricted`-compatible security contexts; Step 1.6 deployed and verified them with the local dev tag. Step 2.1 replaced the basic image build with a digest-pinned distroless build, Step 2.2 pinned the raw Deployment to the captured digest (`forge-api@sha256:74578c79…fec98`), and Step 2.3 verified the live runtime security settings and absent shell through node containerd's OCI runtime spec (`scripts/verify-runtime-security.sh`).

## 3. Runtime and delivery flow

```text
1. Developer commits to Git (workload or GitOps values).
2. GitHub Actions:
   a. lint + unit tests
   b. build image
   c. Trivy scan (HIGH/CRITICAL gate)
   d. Syft SBOM
   e. push to GHCR, capture digest
   f. Cosign keyless sign digest (GitHub OIDC)
   g. open/update PR changing the target env values to the digest
3. Human merges the GitOps PR after checks pass.
4. Argo CD detects the commit, syncs the Argo Application.
5. For workload changes, Argo Rollouts starts a canary:
   - AnalysisTemplate queries Prometheus (error rate, p95 latency)
   - healthy → promote to 100%; unhealthy → abort and roll back
6. Prometheus scrapes forge-api, Argo CD, Rollouts, and cluster components.
7. Alerts route to Alertmanager; the runbook describes the response.
```

## 4. Stateful data boundaries

| State | Location | Source of truth? | Backup / recovery | Notes |
|-------|----------|------------------|-------------------|-------|
| Platform and workload config | Git + GitHub remote | **Yes** | `git clone` from any clone; protected `main` | Rollback via `git revert`. |
| Container images | GHCR | Immutable artifacts | Rebuild from tagged commit if registry unavailable | Deployed by digest; tags are convenience only. |
| `SealedSecret` objects | Git | Yes (encrypted) | Git | Requires the controller sealing key to decrypt. |
| Sealed Secrets sealing key | In-cluster Secret in `sealed-secrets` | No | **Export and store encrypted outside Git** | Critical: losing it prevents decrypting existing sealed secrets. Verify at Phase 4/9. |
| Kubernetes objects (Deployments, Services, etc.) | Cluster etcd | No (derived) | Recreate from Git/GitOps | Ephemeral; kind cluster loss is recoverable via bootstrap. |
| Argo CD state | Cluster | No (derived) | Rebuild from bootstrap + Git | Sync status/history is not critical. |
| Prometheus TSDB | PVC/emptyDir in `observability` | No | None (ephemeral) | 3-day retention; dashboards/rules are in Git. |
| `forge-api` workload data | None (stateless) | N/A | N/A | No database in core. |
| Phase 9 PVC demo data | `data-demo` namespace, local-path PV on host disk | No (exercise only) | Scripted tar + SHA-256 to host path; restore into fresh PVC | Not production data; host-disk loss is a documented gap. |
| OpenTofu state | Local `infra/envs/local/terraform.tfstate` (gitignored) | Yes for IaC | Copy to encrypted offline backup after apply | No remote locking; losing state may require re-import/recreate. |
| Tool versions | `scripts/versions.env` + `docs/TOOLS.md` | Yes | Git | Reinstall from documented versions. |
| Evidence | `docs/evidence/` | Committed snapshots | Git | No secrets; includes commit SHA. |

**State boundary rule:** anything under `gitops/` or `infra/` is declarative; anything in etcd/Prometheus TSDB is derived; PVC data and the sealing key are the only non-derived local state and both require explicit backup procedures.

## 5. Trust boundaries

```text
┌─────────────────────────────┐
│ Developer workstation       │  trusted for Git writes; no cluster-admin from CI
│ git, gh, kubectl, k6        │
└──────────────┬──────────────┘
               │ HTTPS / SSH (OIDC for CI)
┌──────────────▼──────────────┐
│ GitHub (repo + Actions)     │  trusted build control plane
│ least-privilege GITHUB_TOKEN│  no long-lived cloud keys
└───────┬──────────────┬──────┘
        │ publish      │ OIDC sign
┌───────▼──────┐  ┌────▼─────────────┐
│ GHCR         │  │ Fulcio/Rekor     │
│ image digest │  │ (Sigstore public)│
└───────┬──────┘  └──────────────────┘
        │ pull by digest (Argo CD / kubelet)
┌───────▼──────────────────────────────────────────────┐
│ kind-infraforge cluster                              │
│  argocd (admin control plane)                        │
│  forge-dev / forge-staging / forge-prod              │
│    PSS restricted, no cluster-admin, no host mounts  │
│  observability / sealed-secrets / ingress-nginx      │
└──────────────────────────────────────────────────────┘
```

| Boundary | Trusted side | Untrusted / constrained side | Controls |
|----------|--------------|------------------------------|----------|
| Workstation → Git | Approved PRs | Direct pushes to `main` | Branch protection, required checks, small commits. |
| Git → CI | Workflow files on protected branch | PR code from forks | Least-privilege `GITHUB_TOKEN`; no secrets in fork PRs; pin actions by SHA. |
| CI → GHCR/Sigstore | Build job with `packages: write`, `id-token: write` | Other jobs | Job-scoped permissions; no long-lived keys; keyless signing. |
| Registry → Cluster | Signed, scanned digest | Mutable tags | Digest-pinned manifests; Trivy gate; `cosign verify` in evidence; admission policy is stretch unless a policy engine is added. |
| Argo CD → Git | Repo content | Manual live edits | Self-heal + drift detection; Git revert rollback. |
| Workload namespace | `forge-api` process (non-root, read-only, no shell) | Other namespaces / node | PSS restricted, RBAC, resource quotas, no hostPath/hostNetwork; NetworkPolicy declarative (enforcement depends on CNI). |
| Secrets | Sealed Secrets controller | Git readers | SealedSecret only; sealing key exported to encrypted offline storage, never committed. |
| Ingress → workloads | Local host traffic | External networks | Bind locally only; no public exposure; no TLS in core (stretch). |

**Explicit non-claim:** default `kind` CNI (kindnet) is not relied on for NetworkPolicy enforcement. NetworkPolicy manifests may be authored for documentation/policy checks, but enforcement is only claimed if a CNI that enforces them is installed (stretch).

## 6. Resource budget

Approximate steady-state requests/limits for the 6 GB baseline. Actual values are tuned in Phase 7/9 with evidence.

| Component | Approx. requests | Approx. limits | Notes |
|-----------|------------------|----------------|-------|
| kind control plane (kube-apiserver, etcd, scheduler, controller-manager, CoreDNS, kindnet, kube-proxy) | 1.2–1.8 GB | 2.0–2.5 GB | Managed by kind; single node. |
| Argo CD (controller, repo-server, server, redis) | 350–500 MB | 700 MB–1 GB | Disable dex, notifications, ApplicationSet if unused. |
| ingress-nginx | 80–120 MB | 200 MB | Can be skipped on 4 GB using port-forward. |
| metrics-server | 30–50 MB | 100 MB | Needed for HPA. |
| kube-prometheus-stack (Prometheus, Grafana, Alertmanager, operator, node-exporter, kube-state-metrics) | 550–750 MB | 1.2–1.5 GB | 3-day retention, reduced scrape interval, prune unused dashboards/rules. |
| Argo Rollouts controller | 60–100 MB | 200 MB | No dashboard. |
| Sealed Secrets controller | 30–50 MB | 100 MB | Small. |
| `forge-api` (3 envs × 1–2 replicas) | 60–150 MB | 300 MB | Go static binary, low memory. |
| Phase 9 demo/HPA/load | 50–150 MB | 300 MB | k6 runs on host, not in cluster. |
| **Approx. total** | **2.4–3.5 GB** | **5.2–6.5 GB** | Limits are burst ceilings, not steady-state. |

**Implications:**

- 6 GB host: workable with tight limits and one heavy component at a time. Close browsers/IDEs while loading the stack.
- 4 GB host: use the constrained profile: skip ingress-nginx, sync only one environment at a time, use shorter Prometheus retention, defer stretch. If the node still reports pressure/OOM, stop and record the evidence; upgrade to 8 GB before continuing Phase 7/9.
- 8 GB host: headroom for one stretch component (Loki or Tempo or Velero), still one at a time.

## 7. Failure domains and recovery

| Failure | Blast radius | Detection | Recovery |
|---------|--------------|-----------|----------|
| `forge-api` pod crash/delete | One replica; service continues if replica available | Prometheus `up`, kube-state-metrics, alerts | ReplicaSet/Rollout recreates; readiness gates traffic. |
| Bad `forge-api` release | Canary subset, then rollback | Rollout analysis error rate/list errors + metrics | Argo Rollouts aborts; Git revert; verify previous version. |
| Readiness failure | Pod removed from Service endpoints | Readiness probe, endpoints, alert | Fix config or roll back; rollout status. |
| Argo CD OutOfSync / drift | Cluster diverges from Git | Argo CD application health | Self-heal; manual sync; `git revert` for declarative rollback. |
| Prometheus/Grafana down | Loss of observability/alerts | `kubectl --context kind-infraforge -n observability get pods`, unavailable alert (if external) | Restart/uninstall-reinstall from pinned chart; GitOps state. |
| Disk pressure | Node eviction, pod failures, PVC write errors | `df -h`, node conditions, alerts | Free disk (Docker prune safely), reduce retention, recreate cluster if needed. |
| Sealed Secrets key loss | Can't decrypt existing SealedSecrets | Controller logs / secret not created | Restore backed-up key; if lost, re-seal with new key. |
| `kind` node/control-plane loss | Entire cluster | `kubectl` failures, kind logs | `task destroy`/`kind delete` + `task bootstrap`/OpenTofu apply + GitOps reconcile; restore PVC demo data from host backup; seal key from offline backup. |
| Host loss | Everything local | N/A | Clone Git, reinstall pinned tools, rebuild cluster, re-pull signed images by digest, restore offline backups (sealing key, IaC state, PVC demo). |

The single-node `kind` cluster is a **single failure domain**. Availability claims are limited to workload-level self-healing with replicas; node/host loss is recovered through rebuild procedures, not live failover.

## 8. Network and port map (core)

| Path | Port | Exposed how | Notes |
|------|------|-------------|-------|
| kind API server | 6443 (host) | localhost by kind | Context `kind-infraforge`. |
| ingress-nginx HTTP | 80 (host) | kind port mapping | `Host: forge.local`; HTTPS/TLS is stretch. |
| Forge status page | 80 via ingress | `http://forge.local/` | Add `127.0.0.1 forge.local` to `/etc/hosts` for browser. |
| Argo CD UI/API | 8080 local port-forward | `kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443` | No public ingress in core. |
| Grafana | 3000 local port-forward | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80` | Admin password from the in-cluster Grafana Secret (Phase 7); never commit. |
| Prometheus | 9090 local port-forward | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-prometheus 19090:9090` | UI/API for verification. |
| Alertmanager | 9093 local port-forward | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-alertmanager 19093:9093` | Local alert inspection. |
| `forge-api` direct | 18080 local port-forward | `kubectl --context kind-infraforge -n forge-dev port-forward svc/forge-api 18080:80` | Fallback/quick smoke. |

No service in the core is exposed on a public interface or a cloud load balancer.

## 9. Security posture (core)

- **Supply chain:** pinned base images, Trivy HIGH/CRITICAL gate, Syft SBOM, Cosign keyless signature, digest-pinned deployment, traceability record.
- **Runtime:** non-root, read-only rootfs, no shell in distroless image, dropped capabilities, `RuntimeDefault` seccomp, PSS `restricted`. Verified in Step 2.3 for the running `forge-api` pod: UID/GID `65532:65532`, `noNewPrivileges=true`, empty capabilities, read-only rootfs, seccomp `defaultAction=SCMP_ACT_ERRNO`, digest-pinned image/`imageID`, and failed `/bin/sh`, `/bin/bash`, and `/bin/ash` exec probes (`scripts/verify-runtime-security.sh`, `verify_runtime_security=passed`).
- **Secrets:** Sealed Secrets only; no plaintext secret in Git; sealed-secret key backed up offline; CI uses OIDC and least-privilege permissions.
- **Access:** no workload cluster-admin; Argo CD/observability admin access via port-forward and local credentials; kubeconfig not committed.
- **Network:** localhost-only; ingress HTTP; NetworkPolicy enforcement not claimed on default kind CNI; TLS and admission policy engine are stretch.
- **Test hooks:** `POST /chaos` gated by `CHAOS_ENABLED=true` and disabled in `prod` values; documented as a non-production affordance.

## 10. Evolution and stretch path

1. **Core lifecycle** (Phases 1–10): kind, forge-api, Helm, GitOps, CI/supply chain, OpenTofu, observability-lite, Rollouts canary, native reliability, clean-room docs.
2. **Observability depth** (8 GB+): Loki logs, Tempo/OTel traces, retention tuning.
3. **Reliability depth** (8 GB+): Velero + object storage, Chaos Mesh experiments, node drain/network fault drills.
4. **Platform depth**: policy engine (Kyverno/Gatekeeper), NetworkPolicy-enforcing CNI, cert-manager/TLS, Renovate.
5. **Remote target**: optional VPS + k3s or managed Kubernetes after a new ADR with cost/teardown plan; local kind remains the default.
6. **Non-goals unless scope changes**: service mesh, multi-cluster, Vault, external job store, SaaS features.

## 11. Related documents

- [`ROADMAP.md`](../ROADMAP.md) — phase scope, dependencies, timeboxes, exit gates.
- [`docs/EXECUTION_PLAN.md`](EXECUTION_PLAN.md) — step-level commands and evidence.
- [`docs/DECISIONS.md`](DECISIONS.md) — ADRs behind these choices.
- [`docs/RUNBOOK.md`](RUNBOOK.md) — health checks, alerts, recovery.
- [`docs/POSTMORTEMS/TEMPLATE.md`](POSTMORTEMS/TEMPLATE.md) — incident and MTTR template.
