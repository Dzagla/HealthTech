# Query latency report

## Target

- **Leadership latency goal (Evalu8 brief):** Answer all four leadership questions *"fast enough to pull up mid-meeting"* / *"instantly"* across both `default` (`factor = 4`, `554,752` encounters) and `3× default` (`factor = 12`, `1,664,256` encounters) while leaving `clinical.*` untouched on `1 CPU / 1 GB RAM` *(note: the brief mentions "in under an hour" only to describe how slow readmission calculation is today—not as a refresh SLA)*.
- **Measured SLA threshold declared here (note: the brief sets qualitative targets, not a numeric millisecond threshold):**
  - **Mid-meeting SLA: `< 1,000 ms` (`< 1 s`)** per query (applied uniformly across `sample`, `4×`, and `12×`).
  - **Instant-feel diagnostic bar (`< 100 ms`, optional UX reference only):** Flagged separately below to catch queries beginning to degrade at `12×`. Under this stricter bar, `q3_layer` at `12×` (`87.164 ms` warm median, `119.246 ms` latest cold, `134.922 ms` worst warm) **does not pass `< 100 ms` consistently**, even though it stays well under `< 1,000 ms`.
- **Scale factors (from [scale_up.py](../source/scale_up.py)):** `sample` (`1×`, `138,688` encounters, `88 MB` clinical), `DEFAULT_FACTOR = 4` (`554,752` encounters, `319 MB` clinical), `TRIPLE_FACTOR = 12` (`1,664,256` encounters, `935 MB` clinical). Row counts and load times are logged in [row_counts.md](../00_setup/row_counts.md) and [scale_up_notes.md](scale_up_notes.md).

## Method

- **Hardware / container spec:** PostgreSQL `16.16 (Debian 16.16-1.pgdg13+1)`, `cpus: 1`, `mem_limit: 1g`, `shared_buffers = 128MB`, default `work_mem = 4MB` ([source/docker-compose.yml](../source/docker-compose.yml)). Each scale was loaded into a fresh volume (`down -v`, `up -d`) followed by `ANALYZE`.
- **What was timed:** Exact query execution via `psql` `\timing on` with output discarded (`\o /dev/null`), never wrapped in `count(*)` and never given a `LIMIT`.
- **Runs & reported figures:** Each test session runs **1 cold run** (restarting `source-db-1` to clear PostgreSQL `shared_buffers`) + **5 warm runs** via [measure.sh](measure.sh), saving plans to `03_measurement/plans/` and raw timings to [timings.csv](results/timings.csv). Queries re-run across two verification sessions have `N = 10` (or `9`) warm runs in [timings.csv](results/timings.csv); tables below report the exact count `1 + N`, all-run warm median, latest cold run, and all-run worst warm run (no synthetic p95 extrapolation).
- **How to reproduce:**
  ```bash
  03_measurement/measure.sh 01_diagnosis/sql/q2_dx_proc_pairs_asis.sql q2_asis 12 5
  03_measurement/measure.sh 02_reporting_layer/queries/q2_dx_proc_pairs_layer.sql q2_layer 12 5
  ```

## Results

### A. Full matrix across `sample` (`1×`), `default` (`4×`), and `3× default` (`12×`)

| Scenario | Scale | Runs (`cold + warm`) | Warm median (ms) | Latest cold (ms) | Worst warm (ms) | Meets `< 1,000 ms`? |
|---|---|---|---:|---:|---:|---|
| `q1_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 323.694 | 438.171 | 334.347 | Yes (1× only; fails at 4×+) |
| `q2_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 917.973 | 1228.004 | 1448.479 | **No** (`24.8 MB` disk sort) |
| `q3_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 292.050 | 250.944 | 316.255 | Yes (1× only; fails at 4×+) |
| `q4_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 370.466 | 476.508 | 606.507 | Yes (1× only; fails at 4×+) |
| `q1_asis` (`clinical.*`) | `default` (`4×`) | 2 + 10 | 2082.363 | 2331.243 | 2954.934 | **No** (`2.08 s`) |
| `q2_asis` (`clinical.*`) | `default` (`4×`) | 2 + 10 | 6423.888 | 8243.605 | 7263.123 | **No** (`6.42 s`) |
| `q3_asis` (`clinical.*`) | `default` (`4×`) | 2 + 10 | 1578.971 | 1745.681 | 2097.999 | **No** (`1.58 s`) |
| `q4_asis` (`clinical.*`) | `default` (`4×`) | 2 + 10 | 2318.666 | 2461.849 | 2854.545 | **No** (`2.32 s`) |
| `q1_asis` (`clinical.*`) | `3×` (`12×`) | 2 + 10 | 6415.021 | 5826.131 | 7893.051 | **No** (`6.42 s`) |
| `q2_asis` (`clinical.*`) | `3×` (`12×`) | 2 + 10 | 20559.587 | 22131.540 | 27611.421 | **No** (**`20.56 s`**, `298 MB` sort spill) |
| `q3_asis` (`clinical.*`) | `3×` (`12×`) | 2 + 10 | 3760.374 | 4263.934 | 4411.507 | **No** (`3.76 s`) |
| `q4_asis` (`clinical.*`) | `3×` (`12×`) | 2 + 10 | 6968.519 | 7427.272 | 7720.973 | **No** (`6.97 s`) |
| `q1_layer` (star schema, no MV) | `sample` (`1×`) | 1 + 5 | 257.105 | 286.739 | 311.223 | Yes (`6.0 MB` sort spill) |
| `q4_layer` (star schema, no MV) | `sample` (`1×`) | 1 + 5 | 306.505 | 270.385 | 365.157 | Yes (`6.2 MB` sort spill) |
| `q1_layer` (star schema, no MV) | `default` (`4×`) | 2 + 9 | 1883.726 | 1704.114 | 2098.428 | **No** (`23.9 MB` external merge) |
| `q2_layer_nomv` (star schema, no MV) | `default` (`4×`) | 1 + 5 | 6995.075 | 5930.448 | 7534.598 | **No** (`~104 MB` external merge) |
| `q4_layer` (star schema, no MV) | `default` (`4×`) | 1 + 5 | 1342.860 | 1670.577 | 1467.467 | **No** (`25.0 MB` external merge) |
| `q1_layer` (star schema, no MV) | `3×` (`12×`) | 1 + 5 | 6070.561 | 7406.682 | 6495.964 | **No** (`71.6 MB` external merge) |
| `q2_layer_nomv` (star schema, no MV) | `3×` (`12×`) | 1 + 5 | 17651.358 | 23256.192 | 23498.205 | **No** (**`17.65 s`**, `~312 MB` external merge) |
| `q4_layer` (star schema, no MV) | `3×` (`12×`) | 1 + 5 | 5454.535 | 6859.430 | 5809.125 | **No** (`~75 MB` external merge) |
| **`q1_layer_agg` (`reporting.*` MV)** | `sample` (`1×`) | 1 + 5 | **1.532** | 2.089 | 1.839 | **Yes** (`< 100 ms` too) |
| **`q2_layer` (`reporting.*` MV)** | `sample` (`1×`) | 1 + 5 | **1.109** | 1.401 | 1.780 | **Yes** (`< 100 ms` too) |
| **`q3_layer` (`reporting.*` partial index)** | `sample` (`1×`) | 1 + 5 | **8.083** | 13.151 | 8.745 | **Yes** (`< 100 ms` too) |
| **`q4_layer_agg` (`reporting.*` MV)** | `sample` (`1×`) | 1 + 5 | **1.130** | 1.990 | 1.537 | **Yes** (`< 100 ms` too) |
| **`q1_layer_agg` (`reporting.*` MV)** | `default` (`4×`) | 1 + 5 | **2.830** | 1.904 | 3.929 | **Yes** (`< 100 ms` too) |
| **`q2_layer` (`reporting.*` MV)** | `default` (`4×`) | 1 + 5 | **1.671** | 2.057 | 2.405 | **Yes** (`< 100 ms` too) |
| **`q3_layer` (`reporting.*` partial index)** | `default` (`4×`) | 1 + 5 | **31.491** | 38.632 | 56.990 | **Yes** (`< 100 ms` too) |
| **`q4_layer_agg` (`reporting.*` MV)** | `default` (`4×`) | 1 + 5 | **1.429** | 2.315 | 1.642 | **Yes** (`< 100 ms` too) |
| **`q1_layer_agg` (`reporting.*` MV)** | `3×` (`12×`) | 2 + 10 | **2.589** | 3.049 | 4.929 | **Yes** (`< 100 ms` too) |
| **`q2_layer` (`reporting.*` MV)** | `3×` (`12×`) | 2 + 10 | **1.474** | 2.366 | 2.202 | **Yes** (`< 100 ms` too) |
| **`q3_layer` (`reporting.*` partial index)** | `3×` (`12×`) | 2 + 10 | **87.164** | 119.246 | 134.922 | **Yes (`< 1 s`)** — *fails stricter `< 100 ms` on cold/worst* |
| **`q4_layer_agg` (`reporting.*` MV)** | `3×` (`12×`) | 2 + 10 | **2.144** | 2.283 | 2.889 | **Yes** (`< 100 ms` too) |

### B. Simpler alternative 1: Star schema without materialized views (`4×` and `12×`)

At `1×`, raw `q1_asis`, `q3_asis`, and `q4_asis` already ran in `292–370 ms`, so `1×` alone could not separate star-schema indexes from materialized views. Testing the star schema *without* MVs at `4×` and `12×` shows exactly what indexes on a clean star schema can and cannot fix:

- **Q3 succeeds on an index alone:** Partial covering index `ix_fact_enc_readm_eligible` eliminates `95%+` of rows via pre-computed flags and executes via `Index Only Scan` (`Heap Fetches: 0` at `sample`/`4×`), holding **`31.491 ms`** at `4×` and **`87.164 ms`** warm median (`119.246 ms` cold, `134.922 ms` worst) at `12×`.
- **Q1, Q2, and Q4 all fail `< 1,000 ms` without MVs:** Even on normalized dimension keys, PostgreSQL still spills to temp disk under default `4 MB` `work_mem` during `COUNT(DISTINCT)` sorts (`q1_layer`: `23.9 MB` at `4×`, `71.6 MB` at `12×`; `q4_layer`: `25.0 MB` at `4×`, `~75 MB` across 3 workers at `12×`) and cross-bridge joins (`q2_layer_nomv`: `~104 MB` at `4×`, `~312 MB` across 3 workers + `Batches: 16` at `12×`). Measured warm medians degrade **`2.5×`–`4.1×`** from `4×` to `12×` (`q1_layer`: `1.88 s -> 6.07 s`; `q2_layer_nomv`: `7.00 s -> 17.65 s`; `q4_layer`: `1.34 s -> 5.45 s`).

### C. Simpler alternative 2: Indexes alone on a throwaway copy of `clinical` (`4×` and `12×`)

We copied the raw clinical schema into a temporary `clinical_idx_test` schema (`clinical.*` untouched, schema dropped immediately after each scale's runs), created the 5 source `PRIMARY KEY`s plus 5 composite covering B-tree indexes matching Q1–Q4 (`encounters(admission_date, specialty_id, visit_type) INCLUDE (patient_id)`, `encounters(patient_id, admission_date, encounter_id)`, `diagnoses(encounter_id, icd10_code)`, `procedures(encounter_id, cpt_code)`, `billing(encounter_id) INCLUDE (charge_amount, paid_amount, billed_at)`), ran `ANALYZE` on every `clinical_idx_test` table so the planner had full statistics, and timed **1 cold + 5 warm** runs per query via [measure.sh](measure.sh) at both **`4×` and `12×`**:

| Question | Scale | As-is warm median (ms) | `clinical_idx_test` cold (ms) | `clinical_idx_test` warm median (ms) | `clinical_idx_test` worst (ms) | Planner choice & bottleneck (`4×` / `12×`) |
|---|---|---:|---:|---:|---:|---|
| Q1 Busyness (`q1_cit_idx`) | `4×` | 2082.363 | 1748.404 | **2064.303** | 2168.516 | `Seq Scan` (indexes ignored) + `external merge Disk: 23872kB` |
| Q1 Busyness (`q1_cit_idx`) | `12×` | 6415.021 | 7135.405 | **7374.891** | 7593.458 | `Parallel Seq Scan` (indexes ignored) + `~71.6 MB` disk sort |
| Q2 Dx–Proc (`q2_cit_idx`) | `4×` | 6423.888 | 7248.494 | **7036.959** | 7615.617 | `Parallel Seq Scan` (indexes ignored) + `~99.4 MB` sort / `Batches: 8` |
| Q2 Dx–Proc (`q2_cit_idx`) | `12×` | 20559.587 | 21793.021 | **24280.335** | 24932.868 | `Parallel Seq Scan` (indexes ignored) + `~297.7 MB` sort / `Batches: 32` |
| Q3 Readmissions (`q3_cit_idx`) | `4×` | 1578.971 | 2482.895 | **1845.751** | 2105.353 | `Index Scan` (`ix_cit_enc_pat_adm`) + `3032kB` disk sort over all rows |
| Q3 Readmissions (`q3_cit_idx`) | `12×` | 3760.374 | 5027.473 | **4580.871** | 4956.195 | `Index Scan` (`ix_cit_enc_pat_adm`) + `9112kB` disk sort over all rows |
| Q4 Revenue (`q4_cit_idx`) | `4×` | 2318.666 | 2704.348 | **2515.718** | 3899.997 | `Parallel Seq Scan` (indexes ignored) + `~25.0 MB` sort / `Batches: 8` |
| Q4 Revenue (`q4_cit_idx`) | `12×` | 6968.519 | 8615.885 | **7542.057** | 8213.098 | `Parallel Seq Scan` (indexes ignored) + `~75.0 MB` sort / `Batches: 16` |

*(For reference, `sample` `1×` warm medians on `clinical_idx_test` were `372.731 ms`, `1,221.388 ms`, `310.644 ms`, and `370.123 ms`.)*

**Verdict:** No measurable change; the planner did not use the indexes on Q1, Q2, or Q4. Even after `ANALYZE`, `q1_cit_idx_sf*.txt`, `q2_cit_idx_sf*.txt`, and `q4_cit_idx_sf*.txt` all chose `Seq Scan` / `Parallel Seq Scan` because unfiltered full-table aggregations reading 100% of rows gain nothing from B-tree indexes. On Q3, PostgreSQL did use `ix_cit_enc_pat_adm` for `LEAD()`, yet still walked every encounter (`554k` at `4×`, `1.66M` at `12×`). Run-to-run differences (such as `q1_asis` ranging `5.30–7.89 s` vs. `q1_cit_idx` `6.48–7.59 s` at `12×`, and `q4_cit_idx` sitting ~8% above `q4_asis` at median) reflect normal container execution noise rather than index speedup or penalty. Crucially, modifying `clinical.*` also violates *"the clinical database is never touched"* and fixes none of the `payment_status`, ICD-10 dot-drift, or provider-history bugs.

### D. Did it hold at 3× (`4× -> 12×`)?
- **Data growth (`4×` -> `12×`):** Exactly **`3.00×`** encounters (`554,752` -> `1,664,256`), diagnoses (`1.02M` -> `3.07M`), procedures (`505k` -> `1.52M`), and billing (`546k` -> `1.64M`). At `12×`, `clinical.*` (`935 MB`) and total DB (`3,109 MB`) exceed the container's `128 MB` `shared_buffers` and `1 GB` RAM.
- **As-is degradation (`4×` -> `12×`):**
  - `q1_asis`: `2.08 s` -> `6.42 s` (`3.08×`)
  - `q2_asis`: `6.42 s` -> **`20.56 s`** (**`3.20×`**; [q2_asis_sf12.txt](plans/q2_asis_sf12.txt) shows `Batches: 32` hash spill, `external merge Disk: 101064kB + 97768kB + 98928kB` across 3 workers)
  - `q3_asis`: `1.58 s` -> `3.76 s` (`2.38×`)
  - `q4_asis`: `2.32 s` -> `6.97 s` (`3.01×`)
- **Reporting layer scaling (`4×` -> `12×`):**
  - **Q1 (`2.830` -> `2.589 ms`), Q2 (`1.671` -> `1.474 ms`), Q4 (`1.429` -> `2.144 ms`):** Effectively **`O(1)` (`~0.9–1.5×`)**, because the materialized views stay fixed at `864`, `300`, and `312` rows regardless of encounter volume.
  - **Q3 (`31.491` -> `87.164 ms`, `2.77×`, fastest-degrading reporting query):** Reads `287,235` eligible inpatient rows live via `Parallel Index Only Scan` on `ix_fact_enc_readm_eligible` ([q3_layer_sf12.txt](plans/q3_layer_sf12.txt)). It remains **`43×` faster than `q3_asis`** (`3.76 s`) and passes `< 1,000 ms` with `7.4×` headroom even on its `134.922 ms` worst run—but its cold (`119.246 ms`) and worst (`134.922 ms`) runs cross the stricter `100 ms` UX bar, making a monthly readmission summary (`agg_readmission_month_specialty` storing numerator and denominator separately) the first scheduled optimization past `12×`.

### E. What indexes / aggregates cost
- **Storage across scales:**
  - `sample` (`1×`): `88 MB` clinical / `120 MB` reporting (`352 kB` for all 3 MVs + unique indexes).
  - `default` (`4×`): `319 MB` clinical / `473 MB` reporting / `1,043 MB` total DB.
  - `3×` (`12×`): `935 MB` clinical / `1,425 MB` reporting / `3,109 MB` total DB.
- **Refresh wall-clock time (`10 -> 20 -> 21 -> 22 -> 24 -> 23 -> 30`):** `105 s` (`1m 45s`) at `4×`, `398 s` (`6m 38s`) at `12×`—well inside an off-peak 02:00 UTC nightly window.
- **Diagnostic `/dev/shm` finding at `12×`:** Parallel verification queries across `3M+` bridge rows (`tests/idempotence_test.sql`) exceeded Docker's default `64 MB` `/dev/shm`, resolved by setting `max_parallel_workers_per_gather = 0` in the test script and using O(1)-memory `hashtextextended` checksums.

## Before / after

| Query (`warm median`) | `4×` As-is | `4×` Reporting | `4×` Speedup | `12×` As-is | `12×` Reporting | `12×` Speedup |
|---|---:|---:|---:|---:|---:|---:|
| **Q1 Busyness** | 2,082.363 ms | **2.830 ms** | **736×** | 6,415.021 ms | **2.589 ms** | **2,478×** |
| **Q2 Dx–Proc pairs** | 6,423.888 ms | **1.671 ms** | **3,844×** | 20,559.587 ms | **1.474 ms** | **13,948×** |
| **Q3 Readmissions** | 1,578.971 ms | **31.491 ms** | **50×** | 3,760.374 ms | **87.164 ms** | **43×** |
| **Q4 Revenue** | 2,318.666 ms | **1.429 ms** | **1,623×** | 6,968.519 ms | **2.144 ms** | **3,250×** |

## Caveats

- **Cold-run isolation:** Restarting `source-db-1` clears PostgreSQL `shared_buffers` (`128MB`), while the host OS page cache remains warm.
- **Multi-session `N = 10` runs:** Four core comparisons (`q*_asis` at `4×`/`12×`, `q*_layer*` at `12×`) were run across two verification passes (`N = 10` warm runs each; `q1_layer` at `4×` has `N = 9`), whereas initial single-session runs have `N = 5`.
- **Q3 beyond `12×`:** `q3_layer` passes `< 1,000 ms` across all runs at `12×` (`87.164 ms` warm median), but cold (`109.794–119.246 ms`) and worst (`134.922 ms`) already exceed `100 ms`; pre-computing readmission numerator/denominator counts in `04_aggregates.sql` is the clear next step past `1.7M` encounters.
