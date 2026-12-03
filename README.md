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

## Measured performance (`1 CPU / 1 GB RAM`, 1 cold + 5 warm runs)

| Query (`warm median`) | `1×` Sample (`138k` enc.) | `4×` Default (`555k` enc.) | `12×` Future 3× (`1.66M` enc.) |
|---|---|---|---|
| **Q1 Busyness** | `323.7 ms` → **`1.53 ms`** | `1,932.6 ms` → **`2.83 ms`** (`683×`) | `5,764.2 ms` → **`2.89 ms`** (`1,993×`) |
| **Q2 Dx–Proc pairs** | `918.0 ms` → **`1.11 ms`** | `6,185.6 ms` → **`1.67 ms`** (`3,702×`) | `20,640.0 ms` → **`1.30 ms`** (`15,877×`) |
| **Q3 Readmissions** | `292.1 ms` → **`8.08 ms`** | `1,241.1 ms` → **`31.49 ms`** (`39×`) | `3,337.9 ms` → **`82.17 ms`** (`41×`) |
| **Q4 Revenue** | `370.5 ms` → **`1.13 ms`** | `2,067.6 ms` → **`1.43 ms`** (`1,447×`) | `6,046.2 ms` → **`2.08 ms`** (`2,908×`) |

## Repository map

| Folder / File | Purpose |
|---|---|
| [00_setup/](00_setup/checklist.md) | Setup checklist, measured row counts & DB sizes (`1×`, `4×`, `12×`), and schema-vs-DB reflection ([three_sentences.md](00_setup/three_sentences.md)) |
| [01_diagnosis/](01_diagnosis/findings_memo.md) | Source schema permits analysis, annotated source ERD ([erd_source.md](01_diagnosis/erd_source.md), [ERD_AS_IS.png](01_diagnosis/ERD_AS_IS.png)), diagnostic SQL probes, as-is Q1–Q4, and risk-ranked findings memo |
| [02_reporting_layer/](02_reporting_layer/erd/erd_both_layers.md) | Combined ERD, star-schema DDL (`00`–`05`), idempotent ETL (`10`–`90`), Q1–Q4 layer queries, [refresh_runbook.md](02_reporting_layer/refresh/refresh_runbook.md), and plain-English answers ([explained_for_non_dba.md](02_reporting_layer/explained_for_non_dba.md)) |
| [03_measurement/](03_measurement/measurement_report.md) | Benchmark harness ([measure.sh](03_measurement/measure.sh)), scale-up load log ([scale_up_notes.md](03_measurement/scale_up_notes.md)), execution plans, and full latency report (incl. throwaway indexes-only test) |
| [04_decisions/](04_decisions/nosql_memo.md) | `ADR-001` through `ADR-005` (grain, bridges, pre-computation, SCD Type 2, concurrency) and relational vs. NoSQL storage memo |
| [05_memo/memo_to_dr_mensah.md](05_memo/memo_to_dr_mensah.md) | One-page executive memo to Dr. Efua Mensah (392 words, zero jargon) |
| [06_improvement/](06_improvement/improvement.md) | Deliverable 5: Daily Trust & Data-Quality Scorecard ([trust_scorecard.sql](06_improvement/trust_scorecard.sql)) |
| [07_provider_history/](07_provider_history/recoverability.md) | Provider history recoverability probes (`recover_probe.sql`) and hold-out validation evidence |
| [tests/](tests/fresh_load_e2e.sh) | Fresh-load E2E script, 12-assertion idempotence/SCD2 suite ([idempotence_test.sql](tests/idempotence_test.sql)), and live concurrency race demo ([race_condition_demo.md](tests/race_condition_demo.md)) |
| [source/](source/README.md) | Read-only clinical bundle (`docker-compose.yml`, `schema.sql`, `load.sql`, `scale_up.py`, sample CSVs) |

## Quick start & verification

1. **Configure `.env`** from [source/.env.example](source/.env.example) (git-ignored; never commit credentials).
2. **Run full end-to-end fresh load, DDL, double refresh, and idempotence checks (sample extract):**
   ```bash
   bash tests/fresh_load_e2e.sh
   ```
3. **Run the daily trust & reconciliation scorecard:**
   ```bash
   docker compose -f source/docker-compose.yml --env-file .env exec -T db \
     psql -U healthtech -d healthtech -v ON_ERROR_STOP=1 < 06_improvement/trust_scorecard.sql
   ```
4. **Generate scaled extracts (`4×` and `12×`) and benchmark queries:**
   ```bash
   (cd source && python scale_up.py && python scale_up.py --factor 12)
   03_measurement/measure.sh 02_reporting_layer/queries/q1_busyness_layer.sql q1_layer_agg 4 5
   ```
