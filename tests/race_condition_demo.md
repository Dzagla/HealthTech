<!--
  WHAT GOES HERE (LO2, the most lab-dependent objective): a reproducible two-window demo of the race condition between two
  concurrent refreshes, then the same interleaving with your resolution applied. Feeds ADR-005.
  Executed against a small throwaway table (reporting_staging.demo_race_fact) and dropped afterward; live fact tables untouched.
-->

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

Evaluated in [ADR-005](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/04_decisions/ADR-005-refresh-concurrency.md):
1. **Primary guard (`90_refresh_all.sql`):** `SELECT pg_try_advisory_lock(42004200) AS got_lock \gset` before touching any table; if `false`, log `'skipped_locked'` in `reporting.etl_run_log` and exit immediately.
2. **Defense-in-depth (`24_load_fact_encounter.sql`):** `UNIQUE (encounter_id)` + `INSERT ... ON CONFLICT (encounter_id) DO UPDATE` guarantees duplicates cannot exist even if two writes ever serialize cleanly.

## Same interleaving, after the fix (counts)

Reset `reporting_staging.demo_race_fact` to `100` rows (`10000.00`) with `ALTER TABLE ... ADD CONSTRAINT uq_demo_race_enc UNIQUE (encounter_id);` and ran both concurrent sessions wrapped with `pg_try_advisory_lock(42004200)`:
- **Fixed Session A:** acquired lock, `INSERT 0 100` (`ON CONFLICT DO UPDATE`), slept `2s`, `COMMIT`, `unlocked = t`
- **Fixed Session B (started `0.6s` later):** `pg_try_advisory_lock(42004200)` returned `false` -> `session_b_status = skipped_locked`
- **After fix:** **`100` rows, `10000.00` total amount** (exact; throwaway table dropped cleanly after test)

## What the fix does NOT protect against

1. **Processes that bypass `90_refresh_all.sql`:** An ad-hoc script running `10_staging.sql` or `DELETE`/`INSERT` directly without acquiring advisory lock `42004200` will not see Session A's advisory lock (though `UNIQUE` constraints on `fact_encounter`, `fact_billing`, and `dim_provider` still prevent duplicate fact/current rows, concurrent `DROP TABLE` on `reporting_staging.*` would still fail).
2. **Multi-query dashboard snapshots across refresh commits:** An advisory lock only serializes writers; analysts running multi-query reports concurrently with a refresh should wrap their read session in `BEGIN ISOLATION LEVEL REPEATABLE READ;` so all panels read one consistent snapshot.
3. **Different lock keys or external writers:** Advisory locks are cooperative—every refresh entrypoint must use the same constant (`42004200`).
