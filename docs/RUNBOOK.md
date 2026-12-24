# Operational Runbook

**Status:** In progress (2026-12-24): the cluster baseline, `forge-dev` PSS labels, digest-pinned `forge-api` raw deployment/port-forward checks, and in-cluster runtime security checks are verified through Step 2.3. Alert names and later recovery procedures are confirmed as matching phases are implemented.
**Scope:** Local `kind-infraforge` cluster only. This is a learning/portfolio environment; never reuse these procedures against a real or unknown cluster.

## 0. Operating rules

- **Single operator model.** The learner is developer, on-call, and incident commander. Use the incident process for simulated incidents so the habit is practiced.
- **Context guard.** Every command uses `--context kind-infraforge`. Before any destructive action, run:
  ```bash
  kubectl config current-context
  ```
  Continue only if output is `kind-infraforge`.
- **Local only.** No external traffic, no real user data, no cloud credentials.
- **Evidence.** Capture command, output, timestamp, commit SHA, and environment under `docs/evidence/`. Never capture secrets/tokens.
- **Fix forward or roll back via Git.** Prefer `git revert`; do not hand-edit live cluster state except for documented drift experiments.
- **Stop conditions.** OOMKilled/NodePressure, disk >85% full, repeated CrashLoopBackOff, or unknown context: stop adding scope, stabilize, capture evidence, and follow the matching recovery section.

## 1. Severity levels

| Severity | Definition (local learning context) | Response target |
|----------|--------------------------------------|-----------------|
| SEV-1 | Whole cluster unavailable; data-loss risk for Demo PVC; cannot demo core lifecycle | Immediate; stop other work; record timeline |
| SEV-2 | `forge-api` unavailable or SLO burn alert firing in dev/staging; Argo CD unable to reconcile | Same session; mitigate then postmortem |
| SEV-3 | Single replica/degraded component; non-critical observability gap; drift detected | Next work session |
| SEV-4 | Cosmetic/documentation mismatch; no functional impact | Backlog |

## 2. Fast health check

Run these first for any alert:

```bash
kubectl --context kind-infraforge get nodes -o wide
kubectl --context kind-infraforge -n kube-system get pods -l k8s-app=kube-dns
kubectl --context kind-infraforge get namespace forge-dev --show-labels
kubectl --context kind-infraforge get pods -A
kubectl --context kind-infraforge -n forge-dev get pods -l app.kubernetes.io/name=forge-api
kubectl --context kind-infraforge -n argocd get applications
kubectl --context kind-infraforge -n observability get pods
```

After a WSL/Docker restart, wait for `kubectl --context kind-infraforge get --raw='/readyz'` to return `ok` and both CoreDNS pods in `kube-system` to be Ready before running DNS smoke tests; CoreDNS can briefly fail while syncing with the API server.

Workload readiness: before Phase 8 use `kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=60s`; from Phase 8 onward use `kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 60s`.

Workload endpoint smoke via port-forward (verified in Step 1.6; the raw deployment must be running in `forge-dev`):

```bash
cd "$(git rev-parse --show-toplevel)"
kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=60s
kubectl --context kind-infraforge -n forge-dev port-forward svc/forge-api 18080:80 >/tmp/infraforge-pf.log 2>&1 &
PF_PID=$!
trap 'kill "$PF_PID" 2>/dev/null' EXIT
for i in $(seq 1 20); do
  curl -fsS http://localhost:18080/healthz >/dev/null 2>&1 && break
  sleep 1
done
curl -fsS http://localhost:18080/healthz
curl -fsS http://localhost:18080/readyz
curl -fsS http://localhost:18080/version
bash scripts/smoke-workload.sh --url http://localhost:18080
```

Expected: `smoke_workload=passed`, including HTTP 404 for the disabled `POST /chaos`; `/healthz` and `/readyz` return `ok`; `/version` returns JSON; `/` contains `InfraForge`; `/metrics` includes `forge_api_http_requests_total`.

Through ingress (once Phase 3 is implemented):

```bash
curl -fsS -H 'Host: forge.local' http://localhost/healthz
curl -fsS -H 'Host: forge.local' http://localhost/readyz
```

Expected: node `Ready`; CoreDNS pods `Running` and Ready; `forge-dev` exists with `pod-security.kubernetes.io/enforce=restricted` (and `audit`/`warn` restricted); all core pods `Running`/`Completed`; rollout successful; Argo CD apps `Synced`/`Healthy`; `/healthz` and `/readyz` return 2xx; `/metrics` includes `forge_api_http_requests_total`.

### Runtime security check (verified in Step 2.3)

```bash
cd "$(git rev-parse --show-toplevel)"
bash scripts/verify-runtime-security.sh
```

Expected: `verify_runtime_security=passed`. The non-destructive script waits for the API server and node, checks the `kind-infraforge` context and `forge-api` rollout/Ready pod, verifies Deployment and live Pod security contexts (non-root UID/GID `65532:65532`, `RuntimeDefault` seccomp, `allowPrivilegeEscalation: false`, `readOnlyRootFilesystem: true`, capabilities dropped `ALL` with none added, non-privileged), confirms the digest-pinned image and pod `imageID`, inspects the node containerd OCI runtime spec (`noNewPrivileges=true`, empty capabilities, read-only rootfs, seccomp `defaultAction=SCMP_ACT_ERRNO`), and probes `/bin/sh`, `/bin/bash`, and `/bin/ash` (each must fail with an executable-absent error). If a check fails, fix the manifest security context or image in Git; do not disable read-only rootfs or other hardening, and do not add a shell to the runtime image (use an ephemeral debug container). On WSL2, run it after `/readyz` is `ok` and the node is `Ready` in the same invocation; separate `wsl.exe` invocations can restart the Docker/kind node container and increment Pod restart counts without an application crash loop.

## 3. Access quick reference (planned ports)

| Service | Access | Credentials |
|---------|--------|-------------|
| Argo CD UI/API | `kubectl --context kind-infraforge -n argocd port-forward svc/argocd-server 8080:443` | Local admin password from documented bootstrap secret retrieval; never commit it. |
| Grafana | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-grafana 3000:80` | Admin password retrieved locally from the in-cluster Grafana Secret created in Phase 7; never commit it. |
| Prometheus | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-prometheus 19090:9090` | None (localhost). |
| Alertmanager | `kubectl --context kind-infraforge -n observability port-forward svc/kube-prometheus-stack-alertmanager 19093:9093` | None (localhost). |
| `forge-api` | `kubectl --context kind-infraforge -n forge-dev port-forward svc/forge-api 18080:80` | None (localhost). |

Service names are verified in Phase 4/7; update this table if Helm release names differ.

## 4. Alert response table

Alert names are the target contract; confirm exact names in Phase 7 (`platform/observability/rules/`).

| Alert (target) | Meaning | First checks | Immediate action |
|----------------|---------|--------------|------------------|
| `ForgeApiDown` | Prometheus cannot scrape/`up == 0` for `forge-api` | Pods, Service endpoints, port-forward `/healthz`, recent rollout | Check events/logs; roll back recent change; restart only if config is correct. |
| `ForgeApiHighErrorRate` | 5xx ratio above SLO burn threshold | Recent GitOps change, `/metrics`, Rollout status, chaos flag | Disable chaos if enabled; abort/rollback unhealthy rollout; verify errors drop. |
| `ForgeApiHighLatency` | p95 latency above SLO threshold | CPU throttling, HPA state, node pressure, recent deploy | Abort rollout if release-related; scale/rollback; record resource evidence. |
| `KubePodCrashLooping` | Pod restarting repeatedly | `kubectl --context kind-infraforge -n forge-dev describe pod`, `kubectl --context kind-infraforge -n forge-dev logs --previous`, events | Fix config/image or roll back; do not mask with restart loops. |
| `KubeDeploymentReplicasMismatch` | Desired replicas unavailable | Rollout status, scheduling events, quotas/PVC | Resolve scheduling/resource/quota issue; verify readiness. |
| `ArgoCDAppOutOfSync` | Git and cluster differ | `argocd app get <app> --refresh`, diff | Self-heal or sync; investigate who/what changed; record drift evidence. |
| `NodeMemoryPressure` / `NodeDiskPressure` | Host resources exhausted | `free -h`, `df -h`, `kubectl --context kind-infraforge top nodes` (if available), OOM events | Free safe disk/memory; reduce retention/replicas; move to constrained profile. |
| `PrometheusTargetDown` | Scrape target failing | Prometheus targets page, ServiceMonitor labels, network | Fix labels/ports or component; confirm target UP. |
| `ObservabilityStackDown` | Prometheus/Grafana/Alertmanager unavailable | Pods, events, recent Helm change, node pressure | Restore from pinned Helm values; if OOM, reduce resources/retention and record. |

### Alert runbook action checklist

1. Acknowledge in the incident log (timestamp, alert name, severity).
2. Run the Fast Health Check (§2).
3. Capture the alert payload and relevant metrics/logs (redact secrets).
4. Mitigate using the matching recovery procedure below.
5. Verify recovery with the same commands used for detection.
6. Record start/end times for MTTR and open a postmortem if SEV-1/SEV-2.

## 5. Recovery procedures

### 5.1 Pod CrashLoop / not ready / image pull issues

```bash
kubectl --context kind-infraforge -n forge-dev get pods -l app.kubernetes.io/name=forge-api
kubectl --context kind-infraforge -n forge-dev describe pod -l app.kubernetes.io/name=forge-api
kubectl --context kind-infraforge -n forge-dev logs -l app.kubernetes.io/name=forge-api --previous --tail=100
kubectl --context kind-infraforge -n forge-dev get events --sort-by=.lastTimestamp | tail -n 30
```

- If caused by a recent release: `kubectl argo rollouts --context kind-infraforge -n forge-dev abort forge-api` (Phase 8+) and revert the Git commit.
- If caused by bad config: fix in Git, let Argo CD sync.
- If caused by resources/quota: inspect `kubectl --context kind-infraforge -n forge-dev describe resourcequota,limitrange`, node pressure; free memory or reduce replicas/requests.
- Rollback fallback (pre-Rollouts): `kubectl --context kind-infraforge -n forge-dev rollout undo deploy/forge-api`. Prefer Git revert; record any imperative rollback for follow-up.

#### Image pull / digest-resolution failure

```bash
kubectl --context kind-infraforge -n forge-dev describe pod -l app.kubernetes.io/name=forge-api
kubectl --context kind-infraforge -n forge-dev get events --sort-by=.lastTimestamp | tail -n 20
docker image inspect forge-api:0.2.0 --format 'Id={{.Id}} RepoDigests={{json .RepoDigests}}'
cat dist/image-digest.txt
docker exec infraforge-control-plane ctr -n k8s.io images ls -q | grep forge-api || true
```

- **Symptom on local `kind`:** a pod referencing `forge-api@sha256:...` stays `ImagePullBackOff` with `failed to resolve reference "docker.io/library/forge-api@sha256:...": pull access denied, repository does not exist or may require authorization`. Confirm the node has `docker.io/library/forge-api:0.2.0` from `kind load` and that the manifest digest matches `cat dist/image-digest.txt`.
- **Cause:** with Docker 29.10.2 and kind v0.33.0, `kind load docker-image` registered only the tag/import image names in node containerd; no local image name existed for `docker.io/library/forge-api@sha256:...`, so kubelet's CRI pull fell through to a remote registry lookup. Only do this for a local `kind` cluster and an image already loaded by `kind load`; never push or pull secrets/tags from a registry to work around it.
- **Recovery (register the already-loaded image under its digest name, no registry pull):**
  ```bash
  DIGEST="$(cat dist/image-digest.txt)"
  docker exec infraforge-control-plane ctr -n k8s.io images tag --force --skip-reference-check \
    'docker.io/library/forge-api:0.2.0' "docker.io/library/forge-api@${DIGEST}"
  kubectl --context kind-infraforge -n forge-dev rollout status deploy/forge-api --timeout=180s
  kubectl --context kind-infraforge -n forge-dev get pod -l app.kubernetes.io/name=forge-api \
    -o jsonpath='{range .items[*]}{.metadata.name}{" imageID="}{.status.containerStatuses[0].imageID}{"\n"}{end}'
  ```
  Expected: rollout reports `deployment "forge-api" successfully rolled out` and pod `imageID` contains the captured digest suffix. Verify the Deployment reference with `kubectl --context kind-infraforge -n forge-dev get deploy forge-api -o jsonpath='{.spec.template.spec.containers[0].image}'` equals `forge-api@${DIGEST}`.
- If the digest no longer matches after a rebuild: rebuild once with `bash scripts/build-image.sh --tag 0.2.0 --output dist/image-digest.txt`, update the manifest with `yq`, re-run `kind load`, and repeat the digest tag command. Never replace the digest with a tag to make the pull succeed. Roll back by restoring the Deployment manifest from Git (`git checkout -- workloads/forge-api/deploy/raw/deployment.yaml` before commit, or `git revert` after) and re-verify rollout.
- **WSL2 note:** separate `wsl.exe` invocations can stop the Docker/kind node container, which increments pod restart counts and briefly drops readiness; wait for `/readyz` `ok` and node `Ready` in the same invocation before treating a restart as an application CrashLoop.

### 5.2 Bad release / failed canary

```bash
kubectl --context kind-infraforge -n forge-dev get rollout forge-api -o wide
kubectl argo rollouts --context kind-infraforge -n forge-dev get rollout forge-api
kubectl argo rollouts --context kind-infraforge -n forge-dev abort forge-api
```

- Automatic abort is expected for an unhealthy canary; verify `status.abort`/phase and that the stable version is serving.
- Revert the digest commit in Git (`git revert <sha>`), push, and let Argo CD sync. Verify `/version` returns the previous version.
- If the Rollout is stuck: `kubectl argo rollouts --context kind-infraforge -n forge-dev undo forge-api`; capture diagnostics first.
- Confirm analysis queries return data; an empty query must not silently count as success (Phase 8 verification covers this).

### 5.3 Argo CD OutOfSync / drift

```bash
kubectl --context kind-infraforge -n argocd get applications
kubectl --context kind-infraforge -n argocd get application forge-dev -o jsonpath='{.status.sync.status}{" "}{.status.health.status}{"\n"}'
```

- Read-only drift: wait for self-heal; verify `Synced`.
- If sync fails: inspect `argocd app get forge-dev --refresh` (after login/port-forward) or `kubectl --context kind-infraforge -n argocd describe application forge-dev`.
- Rollback declaratively: `git revert <commit>` and push; or use Argo CD history rollback if Git is unavailable (record as exception).
- Never disable self-heal permanently; re-enable and verify.

### 5.4 Observability stack degraded

```bash
kubectl --context kind-infraforge -n observability get pods -o wide
kubectl --context kind-infraforge -n observability describe pod -l app.kubernetes.io/name=prometheus
kubectl --context kind-infraforge -n observability logs -l app.kubernetes.io/name=grafana --tail=100
kubectl --context kind-infraforge top nodes
```

- If OOMKilled: reduce retention/scrape scope or move to constrained profile; do not silently remove rules.
- Re-apply pinned Helm values through GitOps/bootstrap; verify targets UP before resuming canary tests.
- If Alertmanager or Grafana credentials fail: retrieve the in-cluster Secret locally (`kubectl --context kind-infraforge -n observability get secret ...`); do not reset or commit passwords.

### 5.5 Disk pressure

```bash
df -h /
docker system df
kubectl --context kind-infraforge get nodes -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{range .status.conditions[?(@.type=="DiskPressure")]}{.status}{end}{"\n"}{end}'
```

- Remove only safe, known disposable data: old local images/tags not referenced by manifests, stopped containers, dangling build cache (`docker image prune`, `docker builder prune` after checking).
- Reduce Prometheus retention or sync fewer environments.
- If kind storage is corrupt: back up PVC demo data and sealed-secrets key first, then recreate the cluster per §5.7.

### 5.6 PVC demo data restore (Phase 9)

```bash
# Run from repo root; scripts are created in Phase 9 (step 9.3).
bash scripts/backup-data-demo.sh
ls -1t "$HOME/infraforge-backups/data-demo"/data-demo-*.tar.gz | head -n 1
bash scripts/restore-data-demo.sh --yes --archive "$HOME/infraforge-backups/data-demo/<archive>.tar.gz"
```

- Verify SHA-256 checksum and record start/end timestamps for RTO; the scripts write `backup_sha256`, `restore_seconds`, and `rpo_seconds` lines for evidence.
- If restore fails, inspect `kubectl --context kind-infraforge -n data-demo get pvc,pods,events`; recreate the PVC and retry from the verified backup.
- Document whether the backup copy is on the same host disk (known limitation).

### 5.7 Cluster recreation (last resort)

```bash
# 1. Verify the current context (scripts/cluster-delete.sh also enforces this):
kubectl config current-context   # must print kind-infraforge
# 2. Capture evidence and back up offline state first (Phase 4+):
#    - Sealed Secrets sealing key (encrypted, outside Git)
#    - OpenTofu state: bash scripts/backup-iac-state.sh
#    - Phase 9 PVC demo backup: bash scripts/backup-data-demo.sh
# 3. Destroy cluster (requires --yes; refuses any context except kind-infraforge):
bash scripts/cluster-delete.sh --yes        # Phase 6+: bash scripts/destroy.sh --yes
# 4. Recreate:
bash scripts/cluster-create.sh              # current pre-Phase 6 path (pinned kind config)
#    Phase 6/10 target:
#    tofu -chdir=infra/envs/local apply -input=false -auto-approve
#    bash scripts/bootstrap.sh
# 5. Verify cluster, then GitOps reconciliation and workload (Phase 8+ Rollout):
kubectl --context kind-infraforge get nodes -o wide
kubectl --context kind-infraforge get --raw='/readyz'
kubectl --context kind-infraforge -n argocd get applications
kubectl argo rollouts --context kind-infraforge -n forge-dev status forge-api --timeout 180s
curl -fsS -H 'Host: forge.local' http://localhost/readyz
```

- `scripts/cluster-create.sh` uses `platform/kind/kind-config.yaml` and refuses to run if `infraforge` already exists, the config node image differs from `KIND_NODE_IMAGE` in `scripts/versions.env`, Docker is unreachable, or ports 80/443 are busy. It binds ingress ports and the API server to `127.0.0.1` only.
- `scripts/cluster-delete.sh` deletes only the `infraforge` cluster and requires both `--yes` and current context `kind-infraforge`.
- After a WSL/Docker restart, the kind node container may need a short startup window before the API server authorizes requests (for example, `kubectl get nodes` can briefly return `Forbidden`). Wait and retry `kubectl --context kind-infraforge get nodes` before treating it as a cluster failure.
- On 4 GB, wait for each stack component to be Ready before syncing the next.
- Restore the sealed-secrets key before syncing apps that need sealed secrets.
- Record total time from destroy start to verified workload as the recovery time (RTO evidence).

### 5.8 Restore Sealed Secrets key

- Export the controller key only to an encrypted offline location during Phase 4/9.
- To restore, follow the Sealed Secrets controller's documented key restore procedure in `sealed-secrets` namespace, then restart the controller and verify a known `SealedSecret` decrypts.
- Never commit the key or print it in logs/evidence. If the key is lost, generate a new key and re-seal all secrets; document the incident.

## 6. Incident process (simulated and real-local)

1. **Detect/declare.** An alert fires or a check fails. Record UTC/local start time, severity, symptom, and affected namespace/environment.
2. **Stabilize.** Use the runbook; prefer abort/rollback/revert over live surgery. Record every action with timestamp.
3. **Diagnose.** Capture metrics, logs, events, Argo CD sync state, recent commits, and host resource readings before changing state where possible.
4. **Mitigate.** Restore service; keep the cluster in a known state.
5. **Verify.** Re-run the detection check and the fast health check; confirm alert resolves and SLO recovers.
6. **Close.** Record end time; calculate MTTR; identify follow-up actions.
7. **Postmortem.** For SEV-1/SEV-2 or any failed canary exercise, write a dated postmortem using [`POSTMORTEMS/TEMPLATE.md`](POSTMORTEMS/TEMPLATE.md) within 48 hours. Implement at least one concrete improvement and verify it.

### MTTR definition

```text
MTTR = (time service/verification restored) − (time incident declared or alert fired)
```

- Use a consistent clock source (UTC) and state timestamps in the postmortem.
- Record both **time to detect** and **time to recover** when available.
- For drills, start the clock when fault injection begins and stop when the verification check passes.
- MTTR is a measured observation, never an estimate written after the fact without timestamps.

### RPO/RTO for local exercises

Defined in Phase 9 (`docs/RELIABILITY.md`). Target definitions for planning:

- **RPO:** last successful PVC backup (scripted copy) and last pushed Git commit; no claim for Prometheus TSDB or ephemeral cluster state.
- **RTO:** time from cluster loss declaration to `forge-api` verified through GitOps after recreate; measured in the Phase 9/10 clean-room exercise.

## 7. Verification and evidence

- Every recovery procedure ends with a deterministic check (HTTP 2xx, rollout status, Argo CD `Synced/Healthy`, HPA/scale observation, checksum match).
- Evidence goes under `docs/evidence/phase-N/` with commit SHA, environment, commands, and observed output. Redact secrets, tokens, kubeconfigs, and admin passwords.
- If a procedure fails, record the failure and fix the runbook/scripts; do not delete the evidence.

## 8. Placeholder and follow-up list

Commands marked "planned" become executable as phases land. Update this runbook in the same PR that changes an alert, endpoint, service name, or recovery script.

| Item | Owner phase | Status |
|------|-------------|--------|
| Exact Argo CD/Grafana service names and credentials retrieval | 4 / 7 | Planned |
| Alert rule names and thresholds | 7 | Planned |
| Alertmanager local receiver verification (`amtool`) | 7 | Planned |
| Rollout/AnalysisTemplate names and abort commands | 8 | Planned |
| PVC backup/restore scripts and checksum evidence | 9 | Planned |
| Sealed Secrets key export/restore procedure | 4 / 9 | Planned |
| OpenTofu state backup and destroy guard | 6 | Planned |
| Clean-room bring-up timing and MTTR evidence | 9 / 10 | Planned |
| External notification integration (Slack/webhook) | Stretch | Not planned in core |
| TLS/cert-manager procedure | Stretch | Not planned in core |
