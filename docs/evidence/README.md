# Evidence Index and Policy

**Status:** Phase 1 evidence is complete (2026-12-22 UTC); Phase 2 is in progress (Steps 2.1–2.4 recorded 2026-12-23–24 UTC); later phase folders are populated as each phase executes.

## Purpose

Evidence is how InfraForge proves its claims. A reviewer should be able to read a short record, see the exact command and observed result, and reproduce it. Screenshots and dashboards are supporting material, not a substitute for deterministic verification.

## Rules

1. **No secrets.** Never commit tokens, passwords, kubeconfigs, private keys, sealed-secrets keys, or sensitive environment files. Redact before saving.
2. **Commit context.** Every evidence file records the Git commit SHA (`git rev-parse HEAD`), date/time (UTC), environment (OS, RAM, tool versions), command(s) run, and observed output.
3. **Commands first.** Prefer copy-pasteable bash commands with expected pass criteria over prose.
4. **Honest failures.** Failed attempts and diagnosed issues are valuable; record them and the resolution. Do not fabricate or edit output.
5. **No borrowed claims.** Only claim outcomes that were actually observed in this repository/environment.
6. **Size discipline.** Store concise text/log excerpts; avoid large binaries/videos. For a demo GIF/video, link or keep a small compressed file in `docs/demo/` and reference it.
7. **One folder per phase.** Use `docs/evidence/phase-1/` ... `phase-10/`; name files after the step or exercise (e.g., `1.3-kind-cluster.txt`).
8. **Keep it current.** If a later phase invalidates an earlier command/result, add a note and update the evidence during clean-room verification (Phase 10).

## Suggested file header

```text
# Evidence: <phase>.<step> <title>
Commit: <full git sha>
Date (UTC): YYYY-MM-DDTHH:MM:SSZ
Environment: <OS, kernel, RAM, Docker/kind/kubectl/Helm versions>
Command(s):
  <exact commands>
Expected:
  <pass criteria>
Observed:
  <actual output / exit code>
Notes:
  <failures, deviations, follow-ups>
```

## Phase evidence index

| Phase | Folder | Key evidence | Status |
|-------|--------|--------------|--------|
| 1 | `phase-1/` | Tool inventory, toolchain, kind create, cluster smoke, workload skeleton, raw deploy/port-forward, Phase 1 gate/baseline | Complete (Steps 1.1–1.7 verified; tagged `phase-1-baseline`) |
| 2 | `phase-2/` | Hardened image security checks, digest deployment proof, runtime security proof, size/vulnerability baseline | In progress (Steps 2.1–2.4 recorded; 2.5 pending) |
| 3 | `phase-3/` | PSS/quota checks, pod recreation, readiness failure, clean Helm install | Planned |
| 4 | `phase-4/` | GitOps sync, drift self-heal, git revert rollback, sealed secret | Planned |
| 5 | `phase-5/` | CI run, Trivy gate, SBOM, cosign verify, digest traceability PR | Planned |
| 6 | `phase-6/` | OpenTofu plan/apply, destroy/recreate + bootstrap, drift detect | Planned |
| 7 | `phase-7/` | Targets UP, dashboard/rules, SLO doc, alert fired/resolved, runbook action | Planned |
| 8 | `phase-8/` | Healthy canary promoted, unhealthy canary aborted + rolled back | Planned |
| 9 | `phase-9/` | PVC backup/restore checksum, chaos, k6/HPA, postmortem + MTTR, improvement | Planned |
| 10 | `phase-10/` | Clean-room bring-up, verification timings, final evidence index | Planned |

## Outcome summary (to be filled after Phase 10)

Only fill these from verified evidence:

- Reproducible bring-up time: `<TBD>`
- Image promotion trace (commit → CI run → digest → Argo CD revision): `<TBD>`
- SLO/error-budget exercise result and MTTR: `<TBD>`
- Canary healthy promotion / unhealthy rollback timings: `<TBD>`
- PVC restore RTO / backup RPO: `<TBD>`
- Clean-room recreate time: `<TBD>`
