# AGENTS.md — Implementation Guardrails

This repository is **planning-first**. Read this file before executing any step in [`docs/EXECUTION_PLAN.md`](docs/EXECUTION_PLAN.md). If an instruction conflicts with the project handoff constraints (local-first, $0, Linux/4–6 GB, no `latest`, deterministic verification), stop and raise the conflict instead of improvising.

## 1. Operating mode

- Implement only the specific step requested (for example, `Execute step 1.3`). Do not silently pull work forward from later phases.
- Planning-only runs must not create application, Terraform/OpenTofu, Helm, or Argo CD implementation files.
- Follow the dependency order: cluster → manifests → GitOps → CI → observability → canary → chaos/load.
- Small, reviewable commits. One logical change per commit. Do not commit generated secrets, kubeconfigs, state files, or unredacted evidence.
- When a step has a prerequisite that is not satisfied, stop and report the missing prerequisite instead of faking the result.

## 2. Version and pinning policy

- **Never use the `latest` tag** for container images, Helm charts, GitHub Actions, base images, or sample containers. This includes examples, tests, and debug pods.
- Pin container images by **digest** for anything deployed to the cluster. Tags may be used only for local development builds and must be converted to digests before GitOps promotion.
- Pin Helm charts with exact versions (`--version X.Y.Z`). Pin GitHub Actions to full commit SHAs with a version comment. Pin OpenTofu providers and Go modules.
- Pin CLI tool versions in `scripts/versions.env` and document them in `docs/TOOLS.md`. Do not invent a version; verify it exists before writing it.
- `imagePullPolicy: Always` must not be used as a substitute for digest pinning.
- Do not use floating Dockerfile base tags such as `golang:latest` or `distroless:latest`.

## 3. Cross-platform commands

- All documented commands target **bash** on native Linux and **WSL2 on Windows**. Do not assume `cmd.exe` or PowerShell-only syntax.
- Use repo-relative paths and `git rev-parse --show-toplevel`; do not hardcode `E:\...`, `/home/<user>`, or machine-specific paths.
- Use `set -euo pipefail` in scripts. Quote variables. Avoid `sed -i` portability traps and GNU-only flags where a portable alternative is easy.
- Never require interactive prompts in verification commands. Use `--yes`/non-interactive flags only where they are safe and explicit.
- If a command differs on RHEL vs. Debian, document both in `docs/TOOLS.md` and keep the verification command distro-neutral.

## 4. Safety and destructive actions

- Every `kubectl` command in docs/scripts must target `--context kind-infraforge` (or explicitly derive the context from `CLUSTER_NAME=infraforge`). Never run destructive commands against an unknown context.
- Before destructive actions (`kind delete cluster`, `tofu destroy`, `kubectl --context kind-infraforge delete namespace`, `helm uninstall`), verify:
  ```bash
  kubectl config current-context
  ```
  and confirm it is `kind-infraforge`. Refuse to continue otherwise.
- Scope destructive experiments to `infraforge` and its namespaces. They must be repeatable and documented with rollback.
- Do not delete or overwrite unrelated user files. Treat unfamiliar files/changes as potential user work and inspect them first.
- Never disable safety checks, branch protection, PSS, or policy gates to make a test pass.

## 5. Workload behavior preservation

- `forge-api` is a **minimal reference workload**, not a product. Preserve its contract:
  - `GET /` — minimal status page (HTML) showing version and links/status for health, readiness, and version endpoints.
  - `GET /version` — version/commit JSON.
  - `GET /healthz` — liveness, fast, no external dependencies.
  - `GET /readyz` — readiness, reflects whether the process is ready to serve.
  - `GET /metrics` — Prometheus-compatible metrics.
  - `POST /chaos` — **test-only** fault injection, disabled unless `CHAOS_ENABLED=true`; must be disabled in `prod` values.
- Do not add business features, user accounts, billing, or a separate frontend service. Keep the status page static and dependency-free.
- Do not change existing endpoint semantics or metric names unless the step explicitly requires it. Update docs and tests in the same change.
- The workload must stay stateless by default. Persistent storage is introduced only for the Phase 9 reliability exercise, isolated from `forge-api`.

## 6. Security guardrails

- Containers: non-root UID, `allowPrivilegeEscalation: false`, `capabilities.drop: ["ALL"]`, `readOnlyRootFilesystem: true`, `seccompProfile.type: RuntimeDefault`.
- Pod Security Standards: `restricted` for workload namespaces. Do not weaken labels to make a pod schedule; fix the pod.
- No privileged pods, no `hostNetwork`, no `hostPID`, no `hostPath` in workload manifests, no cluster-admin bindings for workloads.
- No plaintext secrets in Git. Use Sealed Secrets for the core local workflow. Never print secret values in logs or evidence.
- Images must pass Trivy HIGH/CRITICAL policy before promotion. Do not add `continue-on-error` or ignore rules to bypass a failing scan.
- GitHub Actions: least-privilege `permissions`, pin actions by SHA, use `id-token: write` only for signing jobs, do not expose secrets to fork PRs.
- NetworkPolicy manifests are declarative only unless a CNI that enforces them is installed. Do not claim enforcement on default `kind` CNI.
- `kind` is a learning/local environment; never expose it to untrusted networks or use it for real data.

## 7. GitOps rules

- Git is the source of truth for everything after bootstrap. Do not `kubectl apply` long-lived workload/config changes directly; change Git and let Argo CD reconcile.
- Manual `kubectl` edits are allowed only for the drift demonstration, then must be reconciled and documented.
- Roll back with `git revert` (preferred) or Argo CD/Rollout controls, not by editing live cluster state.
- Bootstrap-only actions (kind creation, Argo CD install, root Application) belong in documented scripts, not ad-hoc shell history.
- Keep environment overlays (`dev`, `staging`, `prod`) explicit. `prod` must keep `CHAOS_ENABLED=false` and the smallest safe resource profile for the local cluster.
- Do not commit a new image tag without updating the corresponding digest and traceability record.

## 8. Deterministic verification and evidence

- Every change must include exact verification commands and their expected outcome. "Looks good in Grafana" is not verification.
- Do not weaken assertions, skip tests, add `|| true`, ignore exit codes, use `continue-on-error`, or delete failing checks to get green.
- When a test is expected to fail (for example, an unhealthy canary), assert the failure explicitly (check exit code, status, or condition) rather than ignoring it.
- Capture evidence under `docs/evidence/<phase>/` with commit SHA, date/time, environment (OS, RAM, tool versions), command, and observed result. Redact secrets.
- Prefer `kubectl wait`, `rollout status`, `promtool`, `helm lint`, `kubeconform`, `actionlint`, `tofu validate`, and script assertion checks over sleeps/eyeballing.
- If a result is non-deterministic or flaky, diagnose and document it; do not hide it.

## 9. Resource discipline (4–6 GB hosts)

- 6 GB is the working baseline; 4 GB is the constrained profile (ADR-0002). Before adding a component, record its estimated memory and why it is needed now.
- Add one platform component at a time. Verify `kubectl --context kind-infraforge top nodes` (after metrics-server exists) and free host memory before proceeding.
- Do not add Loki, Tempo, Velero, Chaos Mesh, service mesh, Vault, or multi-cluster components as part of core steps.
- Set requests/limits for every workload and platform component. Keep Prometheus retention short (3 days in the local baseline).
- If OOMKilled events or node pressure appear, stop, capture evidence, and reduce scope to the constrained profile rather than weakening checks.

## 10. Documentation requirements

- Every significant decision gets an ADR entry in [`docs/DECISIONS.md`](docs/DECISIONS.md) (use the next ADR number; include status, context, decision, consequences, and verification impact).
- Update [`docs/RUNBOOK.md`](docs/RUNBOOK.md) for every new alert, failure mode, or recovery procedure.
- Update [`CHANGELOG.md`](CHANGELOG.md) under `[Unreleased]` for every user-visible change.
- Update the README only for verified current-state claims; keep roadmap/plan status honest.
- When a step changes a command or artifact path, update both `docs/EXECUTION_PLAN.md` and any referencing docs in the same change.
- Keep `docs/POSTMORTEMS/TEMPLATE.md` usable; every incident simulation gets a dated postmortem with MTTR and implemented action items.

## 11. AI-assistant-specific rules

- Do not fabricate command output, versions, benchmark numbers, MTTR, or evidence. If something was not run, say so.
- Before writing a version pin, verify the version exists (e.g., `helm search repo --versions`, `git ls-remote`, `docker manifest inspect`, `go list -m -versions`).
- Prefer the dedicated tools (read/edit/write) for file changes; use shell for verification.
- If a command fails, diagnose the actual error. Do not silently change scope, swap tools, or mask the failure.
- If the requested step is ambiguous or contradicts the plan, ask before implementing.
- After completing a step, run its verification commands, update the docs/evidence listed for that step, and report exact pass/fail outcomes.
