# ADR-005: Serialize refreshes with a PostgreSQL advisory lock, idempotent upserts, and non-blocking view refreshes

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

Under PostgreSQL's default `READ COMMITTED` isolation level, each statement in a transaction sees snapshots committed before *that statement* began. If two refresh jobs overlap on a `DELETE` + `INSERT` window reload (for example, a cron retry fires while a slow refresh is still running):
1. Session A and Session B both run `DELETE FROM fact_encounter WHERE admission_date BETWEEN ...`, each locking/deleting the old rows.
2. Session A `INSERT`s the new rows and `COMMIT`s; Session B's `INSERT` then either fails on `UNIQUE (encounter_id)` or—without a unique key—**silently inserts duplicate rows**, or leaves an empty window if snapshots interleave across separate transactions.

*(Verified both ways in [tests/race_condition_demo.md](../tests/race_condition_demo.md): two interleaved `READ COMMITTED` sessions on a 100-row throwaway window produced `DELETE 100`/`INSERT 100` + `DELETE 0`/`INSERT 100` = `200` rows / `20000.00`; and two live overlapping `90_refresh_all.sql` sessions against the real `12×` pipeline yielded `run_id = 1` (`success`) and `run_id = 2` (`skipped_locked`, message `'Skipped: another refresh holds advisory lock 42004200'`), plus a deliberate `:ERROR`-trap test yielding `run_id = 3` (`status = 'failed'`, exit `3`, zero orphaned advisory locks).)*

## Decision

Guard the master refresh ([90_refresh_all.sql](../02_reporting_layer/load/90_refresh_all.sql)) with a non-blocking session advisory lock (`pg_try_advisory_lock(42004200)`), enforce `UNIQUE` natural keys + `INSERT ... ON CONFLICT DO UPDATE` in fixed table order across facts/dimensions/bridges, and refresh materialized views with `CONCURRENTLY` outside explicit transaction blocks. Recommend `REPEATABLE READ` for multi-query executive report sessions.

## Alternatives considered

### Alternative A: `SERIALIZABLE` isolation + `SQLSTATE 40001` retry loop

- **How it would work:** Run every ETL step at `ISOLATION LEVEL SERIALIZABLE` and wrap execution in a client retry loop catching `40001` (`serialization_failure`).
- **Why it is attractive:** Mathematically prevents all concurrency anomalies without explicit application-level locking.
- **Why rejected:** Adds retry orchestration complexity in plain `psql` scripts, incurs SSI lock/predicate-tracking memory overhead on a `1 GB` server during `138k+` row bulk upserts, and still wastes CPU/I/O running two competing refreshes in parallel only to roll one back.

### Alternative B: `UNIQUE` keys + `INSERT ... ON CONFLICT DO UPDATE` alone (no advisory lock)

- **How it would work:** Rely solely on unique constraints (`encounter_id`, `billing_id`, `provider_id WHERE is_current`) to resolve collisions between concurrent jobs.
- **Why it is attractive:** Zero lock management.
- **Why rejected:** Two concurrent refreshes still race on `UNLOGGED` `reporting_staging.*` (`DROP TABLE` + `CREATE` collisions!), risk deadlocks if table/row locks interleave differently, and waste half the `1 CPU / 1 GB` server fighting each other—whereas `ON CONFLICT` **combined** with an advisory lock gives defense-in-depth plus clean idempotence on re-runs.

### Alternative C: Blocking `pg_advisory_lock` (wait until lock frees)

- **How it would work:** Block the second job until the first finishes, then immediately re-run the same refresh.
- **Why it is attractive:** Ensures the second trigger eventually runs.
- **Why rejected:** If a slow refresh hangs or triggers pile up in `cron`, queued processes stack up against the `1 GB` connection/memory budget, and immediately re-running the exact window that just finished is redundant. A skipped run logged as `'skipped_locked'` is safer and cleaner.

## Consequences

- **What this buys:** Zero overlapping refresh corruption: a second concurrent invocation immediately logs `status = 'skipped_locked'` in `reporting.etl_run_log` and exits cleanly (*a missed window is cheaper than a duplicated or corrupted one*). Session-level advisory locks automatically release if the ETL connection crashes, and `ON CONFLICT` + `IS DISTINCT FROM` makes crash recovery/re-runs `100%` idempotent (verified: second full run produced `INSERT 0 0` / `UPDATE 0` across all tables).
- **What this costs:** A skipped run waits until the next scheduled window (or manual re-run) if an earlier job overruns, and all manual/ad-hoc refresh scripts must call `90_refresh_all.sql` (or acquire `42004200`) to benefit from the lock.
- **What it costs the client if I am wrong:** If someone bypasses `90_refresh_all.sql` and runs `10_staging.sql` directly during an active refresh, `DROP TABLE` on `reporting_staging.*` would still collide with the active run (mitigated by documenting `90_refresh_all.sql` / `refresh_runbook.md` as the sole entry point).
- **What would make me revisit this:** If HealthTech moves to near-real-time micro-batching (every 5–15 minutes) where skipping overlapping windows causes SLA breaches, requiring a queued worker or CDC stream.

## What this survives

- **Crash & retry safety:** Every stage commits atomically per step in fixed table order (`staging -> dim_date -> dim_provider -> other dims -> facts -> bridges -> MVs`), and re-running after any partial failure converges to the exact same state.
- **Multi-query report consistency:** Analysts running multi-panel dashboards across `fact_encounter` and `fact_billing` can wrap their read session in `BEGIN ISOLATION LEVEL REPEATABLE READ;` so all panels see a single consistent snapshot even during an active nightly refresh.
