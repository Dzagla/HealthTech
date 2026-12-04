# Race condition demo

## Setup (isolation level = READ COMMITTED, default)

Throwaway table created in `reporting_staging` and seeded with `100` rows (`adm_month = '2026-08-01'`, `amount = 100.00` each; total = `100` rows / `10000.00`):

```sql
CREATE UNLOGGED TABLE reporting_staging.demo_race_fact (
    encounter_id integer,
    adm_month    date,
    amount       numeric(10,2)
);
INSERT INTO reporting_staging.demo_race_fact
SELECT g, DATE '2026-08-01', 100.00 FROM generate_series(1, 100) g;
```

## Interleaving script (window A / window B, step by step)

| Step | Window A | Window B | Observed |
|---|---|---|---|
| 1 | `BEGIN;` | | A starts at `READ COMMITTED` |
| 2 | `DELETE FROM reporting_staging.demo_race_fact WHERE adm_month = DATE '2026-08-01';` | | `DELETE 100` (A holds row locks on the 100 old rows) |
| 3 | *(holding uncommitted locks / `pg_sleep(2)`)* | `BEGIN; DELETE FROM reporting_staging.demo_race_fact WHERE adm_month = DATE '2026-08-01';` | **B blocks** waiting on A's row locks |
| 4 | `INSERT INTO ... SELECT ...; COMMIT;` | | A inserts `100` new rows and commits |
| 5 | | *(wakes up after A commits)* `INSERT INTO ... SELECT ...; COMMIT;` | Under `READ COMMITTED`, B's `DELETE` re-evaluates only the old rows (already deleted -> **`DELETE 0`**!) and **never sees A's newly committed 100 rows**, then inserts a second `100` rows |

## Wrong outcome observed (counts)

Measured immediately after both sessions committed:
- **Initial:** `100` rows, `10000.00` total amount
- **Session A output:** `DELETE 100`, `INSERT 0 100`, `COMMIT`
- **Session B output:** `DELETE 0`, `INSERT 0 100`, `COMMIT`
- **After race:** **`200` rows, `20000.00` total amount** (silently **doubled**!)

## Resolution applied: advisory lock (`pg_try_advisory_lock(42004200)`) + `UNIQUE` key + `ON CONFLICT`

Evaluated in [ADR-005](../04_decisions/ADR-005-refresh-concurrency.md):
1. **Primary guard (`90_refresh_all.sql`):** `SELECT pg_try_advisory_lock(42004200) AS got_lock \gset` before touching any table; if `false`, log `'skipped_locked'` in `reporting.etl_run_log` and raise an exception so `make refresh`, cron, and CI exit non-zero without touching any reporting table.
2. **Defense-in-depth (`24_load_fact_encounter.sql`):** `UNIQUE (encounter_id)` + `INSERT ... ON CONFLICT (encounter_id) DO UPDATE` guarantees duplicates cannot exist even if two writes ever serialize cleanly.

## Same interleaving, after the fix (counts)

1. **Throwaway table check (`reporting_staging.demo_race_fact`):** Reset to `100` rows (`10000.00`) with `ALTER TABLE ... ADD CONSTRAINT uq_demo_race_enc UNIQUE (encounter_id);` and ran both concurrent sessions wrapped with `pg_try_advisory_lock(42004200)`:
   - **Fixed Session A:** acquired lock, `INSERT 0 100` (`ON CONFLICT DO UPDATE`), slept `2s`, `COMMIT`, `unlocked = t`
   - **Fixed Session B (started `0.6s` later):** `pg_try_advisory_lock(42004200)` returned `false` -> `session_b_status = skipped_locked`
   - **After fix:** **`100` rows, `10000.00` total amount** (exact; throwaway table dropped cleanly after test)
2. **Live `90_refresh_all.sql` two-session verification (on `12×` DB):**
   - Session A held `pg_advisory_lock(42004200)` for `4s` while Session B executed `/tmp/02_reporting_layer/load/90_refresh_all.sql`:
   - `reporting.etl_run_log` recorded `run_id = 2 | status = 'skipped_locked' | error_text = 'Skipped: another refresh holds advisory lock 42004200'` and raises an exception (exiting non-zero without modifying any reporting table).
   - Separately verified `90_refresh_all.sql` failure handling (`SELECT 1/0;` injected into temp copy of `10_staging.sql`): `etl_run_log` recorded `run_id = 3 | status = 'failed' | error_text = 'division by zero'`, `remaining_locks = 0`, exit code `3`.

## What the fix does NOT protect against

1. **ETL-privileged processes that bypass `90_refresh_all.sql`:** Direct DML on `reporting.*` and `reporting_staging.*` is revoked from `PUBLIC` and `reporting_reader` in [00_roles_schemas.sql](../02_reporting_layer/ddl/00_roles_schemas.sql), blocking ad-hoc non-ETL writes. Only the ETL/owner role itself could collide on `reporting_staging.*` if an operator ran `10_staging.sql` directly instead of `90_refresh_all.sql` (though `UNIQUE` constraints on `fact_encounter`, `fact_billing`, and `dim_provider` still prevent duplicate rows).
2. **Multi-query dashboard snapshots across refresh commits:** An advisory lock only serializes writers; analysts running multi-query reports concurrently with a refresh should wrap their read session in `BEGIN ISOLATION LEVEL REPEATABLE READ;` so all panels read one consistent snapshot.
3. **Different lock keys or external writers:** Advisory locks are cooperative—every refresh entrypoint must use the same constant (`42004200`).
