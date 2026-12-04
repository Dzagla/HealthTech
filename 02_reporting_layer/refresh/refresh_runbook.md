# Refresh runbook

## 1. Schedule
- **Cadence & window:** Nightly at **02:00 UTC** (clinical off-peak hours, avoiding daytime bedside-care load).
- **Scheduler:** Standard OS `cron` (no new scheduling products added). Example cron entry (from repo root):
  ```cron
  0 2 * * * cd /path/to/Lab && make refresh >> /var/log/healthtech_refresh.log 2>&1
  ```
- **Expected duration:** ~2–5 seconds at sample scale (`138k` encounters), **`105 s` (`1m 45s`)** at default scale (`4×`, `555k` encounters), and **`398 s` (`6m 38s`)** at 3× scale (`12×`, `1.66M` encounters) — logged in [scale_up_notes.md](../../03_measurement/scale_up_notes.md).
- **Alerting:** Non-zero exit from `psql -v ON_ERROR_STOP=1` or `status IN ('failed', 'skipped_locked')` in `reporting.etl_run_log` triggers an alert to the Data Engineering on-call / Clinical Informatics support queue.

## 2. What a refresh does
```
clinical.* (read-only)
  ──[10_staging.sql]──> reporting_staging.* (UNLOGGED, cleaned) + reporting.etl_reject
  ──[20_load_dim_date.sql]──> reporting.dim_date
  ──[21_load_dim_provider_type2.sql]──> reporting.dim_provider (SCD Type 2)
  ──[22_load_dim_other.sql]──> reporting.dim_specialty, dim_department, dim_patient, dim_visit_type, dim_diagnosis, dim_procedure
  ──[24_load_fact_encounter.sql]──> reporting.fact_encounter, reporting.fact_billing (as-of provider_sk lookup)
  ──[23_load_bridges.sql]──> reporting.bridge_encounter_diagnosis, bridge_encounter_procedure
  ──[30_refresh_aggregates.sql]──> reporting.agg_dx_proc_pair_counts (CONCURRENTLY)
```
1. Acquires PostgreSQL session advisory lock `42004200` (`pg_try_advisory_lock`) and writes a `running` entry in `reporting.etl_run_log`.
2. Reads `clinical.*` in one short pass into `UNLOGGED` tables (`reporting_staging.*`), applies documented cleaning rules, and logs anomalies to `reporting.etl_reject`.
3. Updates dimensions (`dim_date`, `dim_provider` Type 2, and Type 1 dimensions), then upserts `fact_encounter` and `fact_billing` (using as-of `admission_date` lookup on `dim_provider`), then upserts the bridge tables, and refreshes `agg_dx_proc_pair_counts` concurrently.
4. Updates `reporting.etl_run_log` (`status = 'success'`) and `reporting.etl_control`, then releases the advisory lock.

## 3. How to run it manually

From the repository root:

- **Option A — via host `psql` (when `psql` is installed locally, connecting to `localhost:5433`):**
  ```bash
  set -a && source .env && set +a
  psql "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@localhost:5433/${POSTGRES_DB}" \
    -v ON_ERROR_STOP=1 -f 02_reporting_layer/load/90_refresh_all.sql
  ```
  *(Optional incremental overlapping window, e.g. last 60 days to capture late discharges and 30-day readmission edge updates:)*
  ```bash
  psql "postgresql://${POSTGRES_USER}:${POSTGRES_PASSWORD}@localhost:5433/${POSTGRES_DB}" \
    -v ON_ERROR_STOP=1 -v window_start='2026-07-01' -v window_end='2026-08-31' \
    -f 02_reporting_layer/load/90_refresh_all.sql
  ```

- **Option B — via `docker compose exec` (container-side `psql`, copying `02_reporting_layer/` into `/tmp` so `90_refresh_all.sql` runs natively with `\ir`):**
  ```bash
  docker compose -f source/docker-compose.yml --env-file .env cp 02_reporting_layer db:/tmp/
  docker compose -f source/docker-compose.yml --env-file .env exec -T db \
    psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 -f /tmp/02_reporting_layer/load/90_refresh_all.sql
  ```
  *(Note: `90_refresh_all.sql` uses `\ir` relative includes and `:ERROR` traps so step failures log `status = 'failed'` with `error_text` in `reporting.etl_run_log` and release lock `42004200` before exiting non-zero.)*

## 4. Safe to re-run?
- **Yes — fully idempotent.**
  - Dimensions (`20`, `22`) use `INSERT ... ON CONFLICT DO UPDATE / DO NOTHING` guarded by `IS DISTINCT FROM`.
  - `dim_provider` (`21`) expires `is_current` rows only when `department_id IS DISTINCT FROM staging`; unchanged runs touch `0` rows.
  - Facts (`24`) and bridges (`23`) use `INSERT ... ON CONFLICT DO UPDATE` guarded by `IS DISTINCT FROM` (with a 45–60 day overlapping window for incremental runs so late-closing `discharge_date`s and right-censored readmission flags converge).
  - `etl_reject` uses `ON CONFLICT (source_table, source_pk, reason) DO NOTHING`.
  - Proven in [tests/idempotence_test.sql](../../tests/idempotence_test.sql).

## 5. Concurrency
- `90_refresh_all.sql` takes `pg_try_advisory_lock(42004200)` at startup.
- If a second refresh starts while the first is still running, `pg_try_advisory_lock` returns `false`: the second job logs `status = 'skipped_locked'` in `reporting.etl_run_log` and raises an exception (exiting non-zero so `make refresh`, `cron`, and CI alert immediately) without touching any staging, dimension, fact, or aggregate table.
- A missed refresh window is far cheaper for Dr. Mensah than a duplicated or half-empty window (see `04_decisions/ADR-005-refresh-concurrency.md`). Session-level advisory locks also auto-release if the ETL client crashes or disconnects.

- **Shared-CPU clinical impact:** `10_staging.sql` holds only `ACCESS SHARE` (read-only) locks on `clinical.*`. On `12×` (`1.66M` encounters, `1 CPU`), `1,000` primary-key lookups on `clinical.encounters` measured `21.38 ms` alone vs. `11.39 ms` during `10_staging.sql` (zero lock blocking), though heavy `12×` refreshes (`398 s` total) still share CPU and disk I/O with bedside queries—hence scheduling at `02:00 UTC`.

## 6. Failure recovery

| Symptom | Likely cause | What to do |
|---|---|---|
| `etl_run_log` shows `skipped_locked` | Previous refresh still running or a hung session holds lock `42004200` | Check `SELECT pid, state, query_start, query FROM pg_stat_activity WHERE pid IN (SELECT pid FROM pg_locks WHERE objid = 42004200);`. Wait if active; if orphaned, `SELECT pg_terminate_backend(<pid>);`, then re-run refresh |
| `etl_run_log` shows `failed` (or `running` after hard kill) | SQL/data error caught by `:ERROR` trap, or OS kill (`SIGKILL`) bypassed `psql` | Inspect `etl_run_log.error_text`. `90_refresh_all.sql` rolls back the aborted step, logs `status = 'failed'`, and unlocks `42004200` automatically (`SIGKILL` auto-releases session lock on disconnect). Fix cause and re-run |
| Step `30` (`REFRESH MATERIALIZED VIEW CONCURRENTLY`) failed | First run was `WITH NO DATA` or `uq_agg_dx_proc_pair` missing | Verify `uq_agg_dx_proc_pair` exists; run `REFRESH MATERIALIZED VIEW reporting.agg_dx_proc_pair_counts;` once, then re-run `30_refresh_aggregates.sql` |
| `ex_dim_provider_no_overlap` or `uq_dim_provider_current` violation | Manual edit or out-of-order date ranges in `dim_provider` | Query `reporting.dim_provider` for the offending `provider_id`, inspect `valid_from`/`valid_to`/`is_current`, fix, and re-run `21_load_dim_provider_type2.sql` |
| Readmission counts near extract end look low | Right-censoring edge (`discharge_date > max_date - 30`) or narrow incremental window | Re-run with `window_start` at least 45–60 days before `window_end` so newly closed encounters and 30-day follow-ups update |

## 7. Checks that must pass after every refresh
Run [tests/idempotence_test.sql](../../tests/idempotence_test.sql) (or verify):
1. `SUM(charge_amount)` and `SUM(paid_amount)` in `reporting.fact_billing` equal `clinical.billing` (`265,274,207.01` / `183,612,932.65` at sample scale; `3,183,290,484.12` / `2,203,355,191.80` at `12×`).
2. `COUNT(*)` in `reporting.fact_encounter` equals `clinical.encounters` (`138,688` at sample; `1,664,256` at `12×`).
3. `reporting.dim_provider`: every `provider_id` has **exactly one** `is_current = true` row, and zero date gaps/overlaps.
4. `reporting.agg_dx_proc_pair_counts` totals match live join of `bridge_encounter_diagnosis` × `bridge_encounter_procedure`.
5. `reporting.etl_run_log` latest row shows `status = 'success'` (and `reporting.v_refresh_health` shows `GREEN`).

## 8. Retention / growth (~20%/year)
- At ~20% annual growth (~500k -> ~600k -> ~720k encounters/yr), `fact_encounter` and `fact_billing` stay well under the `12×` tested size (`1,425 MB` reporting).
- Revisit **monthly range partitioning** on `fact_encounter` (`admission_date`), pre-computing readmission counts in `04_aggregates.sql`, and archiving `reporting.etl_reject` / `etl_run_log` (>1 year) when volume approaches `12×` (`1.66M` encounters), where `q3_layer` cold/worst runs reach `119–135 ms`.

## 9. Owners and backup
*(Assign named individuals in both slots at production handoff so operational ownership does not depend on one person.)*
- **Primary Owner:** `[Assign Analytics Engineer — primary on-call]` (maintains `02_reporting_layer/` and nightly `cron` job)
- **Backup Owner:** `[Assign Clinical Informatics DBA — backup on-call]` (holds `reporting_etl` / recovery runbook access and verifies `reporting.v_refresh_health`)
