# HealthTech Analytics: Reporting Layer (DE04 Lab)

PostgreSQL 16 star-schema reporting layer, data-quality diagnosis, SCD Type 2 provider history reconstruction, and latency benchmarks built for Dr. Efua Mensah (Director of Clinical Informatics) without touching the source `clinical` schema.

## Architecture at a glance

- **Strict isolation (`clinical.*` untouched):** Runs inside `reporting` and `reporting_staging` schemas in the same PostgreSQL 16 instance (`1 CPU / 1 GB RAM / 128MB shared_buffers`). The ETL role (`reporting_etl`) holds read-only `SELECT` on `clinical.*`, and analysts (`reporting_reader`) can read only `reporting.*`.
- **Star schema + separated billing grain:**
  - `reporting.fact_encounter` (`1` row = `1` clinical encounter) with as-of `provider_sk` lookups and pre-computed 30-day readmission eligibility/return flags.
  - `reporting.fact_billing` (`1` row = `1` billing line) isolated from diagnosis/procedure bridges so revenue never double-counts and orphan bills remain visible under `Unknown` (`-1`).
  - Unweighted bridges (`bridge_encounter_diagnosis`, `bridge_encounter_procedure`) and eight dimensions with explicit `-1` Unknown members (`dim_date`, `dim_patient`, `dim_provider` SCD Type 2, `dim_department`, `dim_specialty`, `dim_visit_type`, `dim_diagnosis`, `dim_procedure`).
- **Measure-first performance:** Partial index `ix_fact_enc_readm_eligible` serves Q3 (`Index Only Scan`, `Heap Fetches: 0`), while three concurrently refreshed materialized views (`agg_encounters_month_specialty_visit`, `agg_dx_proc_pair_counts`, `agg_revenue_month_specialty`) eliminate `COUNT(DISTINCT)` and cross-bridge disk sorts for Q1, Q2, and Q4.
- **Provider history:** Post-`2025-07-01` transfers are reconstructed directly from `encounters.department_id` (`observed_from_encounters`); pre-`2025-07-01` encounters extend first-observed post-upgrade department backwards (`inferred_from_first_observed`, `98.19%` overall / `80.15%` mover hold-out accuracy); ongoing transfers are tracked via SCD Type 2.

## Measured performance (1 CPU / 1 GB RAM, cold + 5–10 warm runs; `< 1,000 ms` interactive target)

| Query (warm median) | 1× Sample (138k enc.) | 4× Default (555k enc.) | 12× Future 3× (1.66M enc.) |
|---|---|---|---|
| **Q1 Busyness** | 323.7 ms → **1.53 ms** | 2,082.4 ms → **2.83 ms** (736×) | 6,415.0 ms → **2.59 ms** (2,478×) |
| **Q2 Dx–Proc pairs** | 918.0 ms → **1.11 ms** | 6,423.9 ms → **1.67 ms** (3,844×) | 20,559.6 ms → **1.47 ms** (13,948×) |
| **Q3 Readmissions** | 292.1 ms → **8.08 ms** | 1,579.0 ms → **31.49 ms** (50×) | 3,760.4 ms → **87.16 ms** (43×; 119.2 ms cold) |
| **Q4 Revenue** | 370.5 ms → **1.13 ms** | 2,318.7 ms → **1.43 ms** (1,623×) | 6,968.5 ms → **2.14 ms** (3,250×) |

*Legend: each cell shows `Before (clinical.* as-is warm median) → After (reporting.* layer warm median)` and the measured speedup factor. Full cold/worst runs plus `4×`/`12×` no-MV and index-only comparisons are in [measurement_report.md](03_measurement/measurement_report.md).*

## Repository map

| Folder / File | Purpose |
|---|---|
| [00_setup/](00_setup/checklist.md) | Setup checklist, measured row counts & DB sizes (`1×`, `4×`, `12×`), and schema-vs-DB reflection ([three_sentences.md](00_setup/three_sentences.md)) |
| [01_diagnosis/](01_diagnosis/findings_memo.md) | Source schema permits analysis, annotated source ERD ([erd_source.md](01_diagnosis/erd_source.md), [erd_source.png](01_diagnosis/erd_source.png)), diagnostic SQL probes, as-is Q1–Q4, and risk-ranked findings memo |
| [02_reporting_layer/](02_reporting_layer/erd/erd_both_layers.md) | Combined ERD ([erd_both_layers.md](02_reporting_layer/erd/erd_both_layers.md), [erd_both_layers.png](02_reporting_layer/erd/erd_both_layers.png)), star-schema DDL (`00`–`05`), idempotent ETL (`10`–`90`), Q1–Q4 layer queries, [refresh_runbook.md](02_reporting_layer/refresh/refresh_runbook.md), and plain-English answers ([explained_for_non_dba.md](02_reporting_layer/explained_for_non_dba.md)) |
| [03_measurement/](03_measurement/measurement_report.md) | Benchmark harness ([measure.sh](03_measurement/measure.sh)), scale-up load log ([scale_up_notes.md](03_measurement/scale_up_notes.md)), execution plans, and full latency report (incl. `4×` & `12×` unaggregated star-schema and `clinical_idx_test` runs) |
| [04_decisions/](04_decisions/nosql_memo.md) | `ADR-001` through `ADR-005` (grain, bridges, pre-computation, SCD Type 2, concurrency) and relational vs. NoSQL storage memo |
| [05_memo/memo_to_dr_mensah.md](05_memo/memo_to_dr_mensah.md) | One-page executive memo to Dr. Efua Mensah (under 390 words, zero jargon) |
| [06_improvement/](06_improvement/improvement.md) | Deliverable 5: Daily Trust & Data-Quality Scorecard ([trust_scorecard.sql](06_improvement/trust_scorecard.sql)) |
| [07_provider_history/](07_provider_history/recoverability.md) | Provider history recoverability probes (`recover_probe.sql`) and hold-out validation evidence |
| [tests/](tests/fresh_load_e2e.sh) | Fresh-load E2E script, 12-assertion idempotence/SCD2 suite ([idempotence_test.sql](tests/idempotence_test.sql)), and live concurrency race demo ([race_condition_demo.md](tests/race_condition_demo.md)) |
| [source/](source/README.md) | Read-only clinical bundle (`docker-compose.yml`, `schema.sql`, `load.sql`, `scale_up.py`, sample CSVs) |

## Quick start & verification

1. **Configure root `.env`:** Copy [source/.env.example](source/.env.example) to `.env` in the **repository root** (`cp source/.env.example .env`) and set `POSTGRES_PASSWORD` (required by `Makefile`, `tests/fresh_load_e2e.sh`, and `03_measurement/measure.sh`; git-ignored).
2. **Run full end-to-end fresh load, DDL, double refresh, and idempotence checks (from repo root, sample extract):**
   ```bash
   bash tests/fresh_load_e2e.sh
   ```
3. **Run the daily trust & reconciliation scorecard (from repo root):**
   ```bash
   docker compose -f source/docker-compose.yml --env-file .env exec -T db \
     psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 < 06_improvement/trust_scorecard.sql
   ```
4. **Generate scaled extracts (`4×` and `12×`) inside `source/`, then benchmark queries from repo root:**
   ```bash
   # Step A: generate data inside source/ (runs scale_up.py)
   (cd source && python scale_up.py && python scale_up.py --factor 12)

   # Step B: run from repository root
   03_measurement/measure.sh 02_reporting_layer/queries/q1_busyness_layer.sql q1_layer_agg 4 5
   ```
