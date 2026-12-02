<!--
  WHAT GOES HERE: the "documented schedule" Dr Mensah asked for. Written so that someone who is NOT you can
  run, diagnose and recover the refresh at 3am. Not a black box one analyst alone runs.
  NOTE: scheduling inside Claude/this tool is not available on the free plan; schedule it with
  cron / pg_cron (if already available on your PostgreSQL; else plain cron) and just document it here.
  No new products this year.
-->

# Refresh runbook

## 1. Schedule
- When (e.g. nightly, hour), why that time (clinical off-peak), expected duration (measured), who is notified on failure.

## 2. What a refresh does (diagram + 5 lines)
Source (clinical, read-only) -> staging -> dimensions -> facts/bridges -> aggregates -> checks

## 3. How to run it manually
```bash
# TODO exact command(s)
```

## 4. Safe to re-run? 
- Idempotent how (window reload / upsert), proof reference: tests/idempotence_test.sql

## 5. Concurrency
- What happens if two refreshes start together (advisory lock), what the second one does, what the logs show.

## 6. Failure recovery
| Symptom | Likely cause | What to do |
|---|---|---|

## 7. Checks that must pass after every refresh
- row-count reconciliation vs source, totals tie-out, no duplicate current provider rows, etc.

## 8. Retention / growth (data grows ~20%/yr): when to revisit (partitioning? only if measured)

## 9. Owner(s) and backup person (dependence on one person is a risk Dr Mensah cares about)
