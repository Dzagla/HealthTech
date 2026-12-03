<!--
  DELIVERABLE 2c: Aligned to the shared "Measurement report" template in templates.md
  while capturing all sections A-F required by the lab rubric.
-->

# Query latency report

## Target

- **Leadership latency goal (from [lab_brief.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/lab_brief.md#L45-L60)):** Answer all four leadership questions *"fast enough to pull up mid-meeting"* (sub-second interactive dashboard response; well under the prior 1-hour readmission bottleneck), while leaving `clinical.*` untouched and running on `1 CPU / 1 GB RAM`.
- **Target threshold used here:** `< 1,000 ms` (< 1 s) warm median and `< 100 ms` interactive dashboard target per query.
- **Scale status:** Measured on **`sample`** (`138,688` encounters, `88 MB` clinical / `120 MB` reporting). `default` and `3×` scaled runs remain pending `scale_up.py` in `source/` (logged in [scale_up_notes.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/scale_up_notes.md)).

## Method

- **Hardware / container spec:** PostgreSQL `16.16 (Debian 16.16-1.pgdg13+1)`, `cpus: 1`, `mem_limit: 1g`, `shared_buffers = 128MB`, default `work_mem = 4MB` ([source/docker-compose.yml](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/source/docker-compose.yml)).
- **What was timed:** Exact query execution via `psql` `\timing on` with output discarded (`\o /dev/null`), never wrapped in `count(*)` and never given a `LIMIT`.
- **Runs & reported figures:** **1 cold run** (achieved by restarting `source-db-1` to clear PostgreSQL `shared_buffers`) + **5 warm runs** back-to-back per query via [measure.sh](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/measure.sh), capturing `EXPLAIN (ANALYZE, BUFFERS)` plans to `03_measurement/plans/` and raw timings to [timings.csv](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/results/timings.csv). With `N = 5` warm runs, `Worst` equals the 5th-run maximum (p95 is reported as max-of-5 without extrapolation).
- **How to reproduce:**
  ```bash
  03_measurement/measure.sh 01_diagnosis/sql/q1_busyness_asis.sql q1_asis sample 5
  03_measurement/measure.sh 02_reporting_layer/queries/q1_busyness_layer.sql q1_layer_agg sample 5
  ```

## Results

| Scenario (5 warm runs, `sample`) | Runs (cold + warm) | Warm median (ms) | Cold (ms) | Worst warm (ms) | Target met (< 100 ms)? |
|---|---|---:|---:|---:|---|
| `q1_asis` (`clinical.*`) | 1 + 5 | 323.694 | 438.171 | 334.347 | No (`external merge` spill) |
| `q2_asis` (`clinical.*`) | 1 + 5 | 917.973 | 1228.004 | 1448.479 | No (`24.8 MB` disk sort) |
| `q3_asis` (`clinical.*`) | 1 + 5 | 292.050 | 250.944 | 316.255 | No (2× `Seq Scan` + spill) |
| `q4_asis` (`clinical.*`) | 1 + 5 | 370.466 | 476.508 | 606.507 | No (`Batches: 2` + spill) |
| `q1_layer` (indexed `fact_encounter`, pre-MV) | 1 + 5 | 257.105 | 286.739 | 311.223 | No (`COUNT(DISTINCT)` spill) |
| `q4_layer` (indexed `fact_billing`, pre-MV) | 1 + 5 | 306.505 | 270.385 | 365.157 | No (`COUNT(DISTINCT)` spill) |
| **`q1_layer_agg` (`agg_encounters_month_specialty_visit`)** | 1 + 5 | **1.532** | **2.089** | **1.839** | **Yes** |
| **`q2_layer` (`agg_dx_proc_pair_counts`)** | 1 + 5 | **1.109** | **1.401** | **1.780** | **Yes** |
| **`q3_layer` (`fact_encounter` partial index only)** | 1 + 5 | **8.083** | **13.151** | **8.745** | **Yes** (`Index Only Scan`, 0 heap fetches) |
| **`q4_layer_agg` (`agg_revenue_month_specialty`)** | 1 + 5 | **1.130** | **1.990** | **1.537** | **Yes** |

### A. As-is (`clinical.*`) plan bottlenecks
- [q1_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q1_asis_sfsample.txt): `Seq Scan on encounters` + `Sort Method: external merge Disk: 5968kB` (`temp read=746 written=748`).
- [q2_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_asis_sfsample.txt): Parallel `Seq Scan` across `diagnoses`, `procedures`, `encounters` + `Parallel Hash Join` + `external merge Disk: 13184kB + 11664kB`.
- [q3_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_asis_sfsample.txt): 2× `Seq Scan on encounters` + `WindowAgg` (`LEAD()`) + `external sort Disk: 7184kB`.
- [q4_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q4_asis_sfsample.txt): `Seq Scan on billing` + `Seq Scan on encounters` + 2-batch hash spill + `external merge Disk: 6248kB`.

### B. Reporting layer plan evidence
- [q1_layer_agg_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q1_layer_agg_sfsample.txt): `Seq Scan on agg_encounters_month_specialty_visit` (864 rows, `Memory: 86kB`, Execution `1.108 ms`).
- [q2_layer_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_layer_sfsample.txt): `Seq Scan on agg_dx_proc_pair_counts` (300 rows, `Memory: 62kB`, Execution `0.194 ms`).
- [q3_layer_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_layer_sfsample.txt): **`Index Only Scan using ix_fact_enc_readm_eligible`** (`Heap Fetches: 0`, 23,950 eligible rows, Execution `9.612 ms`)—no materialized view needed.
- [q4_layer_agg_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q4_layer_agg_sfsample.txt): `Seq Scan on agg_revenue_month_specialty` (312 rows, `Memory: 50kB`, Execution `0.446 ms`).

### C. Simpler alternative: indexes alone on a throwaway copy of `clinical`
Tested in a temporary `clinical_idx_test` schema (5 warm runs each, dropped immediately after; `clinical.*` untouched) with composite covering indexes (`encounters(admission_date, specialty_id, visit_type) INCLUDE (patient_id)`, `encounters(patient_id, admission_date, encounter_id)`, `diagnoses(encounter_id, icd10_code)`, `procedures(encounter_id, cpt_code)`, `billing(encounter_id) INCLUDE (charge_amount, paid_amount, billed_at)`):

| Question | Indexes added (`clinical_idx_test`) | Scale | Warm median (ms) | Meets `< 100 ms`? | Why |
|---|---|---|---:|---|---|
| Q1 Busyness | `ix_cit_enc_adm_spec` | `sample` | 372.731 | No | Unfiltered `GROUP BY` + `COUNT(DISTINCT)` still scans & sorts all 138k rows |
| Q2 Dx–Proc pairs | `ix_cit_dx_enc`, `ix_cit_proc_enc` | `sample` | 1221.388 | No | Unfiltered network-wide join still materializes & sorts 237k pairs |
| Q3 Readmissions | `ix_cit_enc_pat_adm` | `sample` | 310.644 | No | `LEAD()` window over all patients still runs across 138k rows |
| Q4 Revenue | `ix_cit_bill_enc` | `sample` | 370.123 | No | Unfiltered `SUM` + `COUNT(DISTINCT)` still scans & sorts all 136k bills |

**Verdict:** Adding indexes alone to `clinical.*` fails both technically (no improvement on full-extract aggregations/sorts) and operationally (violates the *"clinical database is never touched"* rule, fixes none of the `payment_status`/ICD-10 errors, and leaves provider history unrecorded).

### D. Did it hold at 3×?
- **Not yet measured** (`scale_up.py` is not yet in `source/`).
- **Expected behaviour from observed plans:** `q1_asis`–`q4_asis` and `clinical_idx_test` already spill `6–25 MB` to temp disk at `sample` scale and will degrade super-linearly (especially `Q2` and `Q3`'s external sorts) at default and 3× scale. Conversely, `q1_layer_agg` (`864` rows), `q2_layer` (`300` rows), and `q4_layer_agg` (`312` rows) scale with **distinct months × specialties** rather than raw encounter volume, remaining ~1–2 ms at 3×; `q3_layer` scales linearly on a narrow `Index Only Scan` (~25–30 ms projected at 3×).

### E. What indexes / aggregates cost
- **Storage (`reporting.*` total = `120 MB` at sample scale vs. `88 MB` clinical DB):**
  - `fact_encounter`: `15 MB` table + `17 MB` indexes (`32 MB`)
  - `fact_billing`: `13 MB` table + `19 MB` indexes (`32 MB`)
  - `bridge_encounter_diagnosis`: `13 MB` table + `19 MB` indexes (`32 MB`)
  - `bridge_encounter_procedure`: `6,440 kB` table + `9,632 kB` indexes (`16 MB`)
  - All 3 materialized views + unique indexes combined: **`352 kB`** (`192 kB` + `96 kB` + `64 kB`).
- **Load time:** Full two-pass E2E refresh (including staging, SCD2 provider history, facts, bridges, and concurrent MV refreshes) completes in a few seconds at `sample` scale (measured end-to-end inside [tests/fresh_load_e2e.sh](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/tests/fresh_load_e2e.sh)).

## Before / after

| Query / stage (`sample` warm median) | Before (`clinical.*`) | After (`reporting.*`) | Speedup |
|---|---:|---:|---|
| Q1 Busyness | 323.694 ms | **1.532 ms** | **211× faster** |
| Q2 Diagnosis–procedure pairs | 917.973 ms | **1.109 ms** | **828× faster** |
| Q3 30-day readmissions | 292.050 ms | **8.083 ms** | **36× faster** |
| Q4 Monthly specialty revenue | 370.466 ms | **1.130 ms** | **328× faster** |

## Caveats

- **Cold-run isolation:** Restarting `source-db-1` clears PostgreSQL `shared_buffers` (`128MB`), but host/OS page cache remains warm, so cold timings isolate PostgreSQL buffer misses rather than cold physical disk reads.
- **Scaled datasets pending:** `scale_up.py` is not yet in `source/`; `default`-factor and `3×`-factor runs in [scale_up_notes.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/scale_up_notes.md) must be executed once `scale_up.py` is available.
- **Throwaway `clinical_idx_test` caveat:** Measured with 5 warm runs directly via `\timing` (without separate container-restart cold runs) because it immediately confirmed B-tree indexes alone did not eliminate full-table sorts.
