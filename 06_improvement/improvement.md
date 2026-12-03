<!--
  DELIVERABLE 5: ONE improvement beyond the brief, aligned to the shared "Improvement beyond the brief"
  headings in templates.md, with the working SQL built in 06_improvement/trust_scorecard.sql.
-->

# Improvement beyond the brief: Daily Trust & Data-Quality Scorecard

## The problem it solves

Two tensions sit at the heart of Dr. Mensah's brief ([lab_brief.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/lab_brief.md)):
1. ***"Efua is told it's 'fine,' and distrusts that."*** Without an automated daily reconciliation and anomaly check, neither Dr. Mensah nor an on-call analyst knows before a board meeting whether last night's refresh succeeded, was skipped, dropped rows, or accumulated new orphan/date faults.
2. ***"Not a black box one analyst alone runs."*** If a refresh fails or skips silently at 02:00 UTC, leadership sees stale yesterday's numbers without realizing it until someone manually inspects database logs.

## What I built

Created and tested [trust_scorecard.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/06_improvement/trust_scorecard.sql), which deploys two read-only views in `reporting.*` (granted to `reporting_reader`) and outputs a live pre-meeting health report:

1. **`reporting.v_refresh_health`:** Reads `reporting.etl_run_log` and returns a single `GREEN` / `AMBER` / `RED` freshness signal, latest run status (`success`, `skipped_locked`, `failed`), hours since last successful refresh, loaded row counts, and reject count.
2. **`reporting.v_data_quality_scorecard`:** Reconciles `reporting.*` vs. `clinical.*` and `reporting.etl_reject` across 5 checks:
   - Encounter tie-out (`138,688 / 138,688` — `PASS`, surfacing `95` orphan patients + `240` orphan providers mapped to `-1`)
   - Billing dollar tie-out (`$265,274,207.01 / $183,612,932.65` — `PASS`, surfacing `311` orphan bills = `$636,177.56` under `Unknown`)
   - Encounter date & open-stay exceptions (`180` inverted, `565` open — `WARN`, excluded from readmissions)
   - Provider department history coverage (`81,106` observed / `57,342` inferred — `PASS`, asserting `1` current row per provider)
   - Quarantined anomaly breakdown (`1,106` rows in `reporting.etl_reject` grouped by reason)

### How to use it
```bash
docker compose -f source/docker-compose.yml --env-file .env exec -T db \
  psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 < 06_improvement/trust_scorecard.sql
```
Or query directly as `reporting_reader`: `SELECT * FROM reporting.v_refresh_health;` and `SELECT * FROM reporting.v_data_quality_scorecard;`.

### Alternatives considered and rejected
- **Readmission patient-level drill-down view:** Useful for clinical chart audits, but solves only Q3 whereas the trust scorecard protects *all four* reports plus refresh reliability every day.
- **Refresh health alert view only (`etl_run_log`):** Catches failed/skipped runs, but leaves Dr. Mensah blind to silent source drift (new orphan billing dollars or rising inverted dates) when a job technically succeeds.
- **External monitoring tool (Grafana/Prometheus):** Violates *"no new products this year"*; SQL views inside PostgreSQL need zero extra infrastructure.

## What it is worth to Dr. Mensah

- **Replaces "trust me, it's fine" with verifiable proof:** Dr. Mensah gets exact tie-out numbers (`$265.3M` billed, `$183.6M` paid, `138,688` encounters) and a `GREEN`/`AMBER`/`RED` freshness signal before every leadership meeting.
- **Cuts pre-meeting audit & on-call triage time:** Any backup analyst can diagnose staleness or source drift in one command (`< 1s`) instead of hunting through five tables or waiting on the original builder.
- **Lowers readmission penalty & compliance exposure:** Flags inverted dates, open stays, and inferred vs. observed provider-history counts immediately whenever source data quality shifts.

## What it cost

- **Complexity & storage:** Two lightweight views (`0 bytes` stored on disk; reuses `reporting.etl_run_log` and `reporting.etl_reject`).
- **Limits & operational trade-off:** `v_data_quality_scorecard` issues live `COUNT(*)` / `SUM()` queries against `clinical.encounters` and `clinical.billing` when opened (`< 50 ms` at sample scale), so it should be run post-refresh at 02:00 UTC or once before leadership meetings rather than polled every few seconds during clinical peak hours; if `00_roles_schemas.sql` drops and recreates `reporting`, re-run `06_improvement/trust_scorecard.sql` afterward.
