# Postmortem: <short incident title>

> **Blameless:** This document examines systems, conditions, and decisions, not individuals. The goal is learning and a concrete improvement.

## Metadata

| Field | Value |
|-------|-------|
| Postmortem ID | PM-YYYY-MM-DD-NN |
| Date | YYYY-MM-DD |
| Author / Incident commander | <name/role> |
| Status | Draft / In review / Final |
| Severity | SEV-1 / SEV-2 / SEV-3 / SEV-4 |
| Environment | local `kind-infraforge` (namespace: `<env>`) |
| Services affected | `<forge-api / Argo CD / observability / cluster>` |
| Related commit(s) | `<sha>` |
| Related alert(s) | `<alertname>` |
| Evidence folder | `docs/evidence/phase-N/` |

## Summary

Two to four sentences: what happened, who/what was affected, how it was detected, and how it was resolved.

## Impact

- **User-visible impact:** <e.g., HTTP 5xx for 4 minutes on forge-dev; no prod/real users>
- **Duration:** <start → end, clock source>
- **Detection:** <alert name / manual check>
- **Data impact:** <none / PVC demo data restored / unknown>
- **SLO/error budget impact:** <e.g., 0.4% of 30-day budget consumed>

## Timeline

Use UTC and record what was observed vs. what was done.

| Time (UTC) | Event / action | Source (alert, command, observation) |
|------------|----------------|--------------------------------------|
| HH:MM | Fault injected or change merged | `<sha>` / chaos command |
| HH:MM | Alert fired or check failed | `<alertname>` / `<command>` |
| HH:MM | Incident declared | Runbook §6 |
| HH:MM | Diagnosis noted | `<metrics/logs/events>` |
| HH:MM | Mitigation applied | `<abort/git revert/restore>` |
| HH:MM | Service verified recovered | `<command + result>` |
| HH:MM | Incident closed | Runbook §6 |

## MTTR and recovery metrics

| Metric | Value | How measured |
|--------|-------|--------------|
| Time to detect | `<Xm>` | fault/merge time → alert/first failing check |
| Time to mitigate | `<Xm>` | detection → mitigation applied |
| **MTTR** | `<Xm>` | (verified recovery time) − (incident declared or alert fired time) |
| RTO achieved | `<Xm>` | for restore/recreate exercises |
| RPO achieved | `<last backup/commit age>` | for data-loss exercises |

State the exact timestamps used; do not estimate after the fact.

## Root cause and contributing factors

- **Trigger:** <the change, fault, or condition that started the incident>
- **Root cause:** <the underlying system/config/process cause; use "5 whys" or causal tree if useful>
- **Contributing factors:**
  - <monitoring gap, resource pressure, missing guardrail, ambiguous runbook, etc.>
- **What went well:**
  - <detection, runbook, rollback, evidence, etc.>
- **What went poorly:**
  - <delays, missing data, confusing alert, etc.>

## Lessons learned

- **Technical:** <what changed in our understanding of the platform>
- **Process:** <what changed in how we build/release/operate>
- **Documentation:** <runbook/ADR/README updates needed>

## Action items

Every incident needs at least one concrete, verifiable improvement. No "be more careful" items.

| ID | Action | Owner | Priority | Verification | Status |
|----|--------|-------|----------|--------------|--------|
| AI-1 | <e.g., add burn-rate alert / tighten readiness probe / shorten analysis window> | <owner> | P1/P2 | `<exact command or test>` | Open / Done |
| AI-2 | <e.g., document recovery step in RUNBOOK §5.x> | <owner> | P2 | `grep`/review + dry run | Open / Done |
| AI-3 | <e.g., add evidence capture to script> | <owner> | P3 | `<command>` | Open / Done |

## Evidence links

- Metrics/dashboard queries: `<Prometheus query / screenshot path>`
- Logs: `<redacted path>`
- Git commits / PRs: `<sha/URL>`
- Argo CD/Rollout status: `<captured output>`
- Runbook sections used: `<links>`

## Follow-up review

- [ ] Action items assigned and tracked with verification commands.
- [ ] At least one improvement implemented and verified.
- [ ] Runbook and ADRs updated where needed.
- [ ] Evidence stored without secrets.
- [ ] Reviewed with the "what would make this impossible to repeat?" question.
