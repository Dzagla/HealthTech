<!--
  DELIVERABLE 2c: Aligned to the shared "Measurement report" template in templates.md
  while capturing all sections A-F required by the lab rubric across sample (1x), default (4x), and 3x (12x).
-->

# Query latency report

## Target

- **Leadership latency goal (from [lab_brief.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/lab_brief.md#L45-L85)):** Answer all four leadership questions *"fast enough to pull up mid-meeting"* across both `default` (`factor = 4`, `554,752` encounters) and `3× default` (`factor = 12`, `1,664,256` encounters) while leaving `clinical.*` untouched on `1 CPU / 1 GB RAM`.
- **Target threshold used here:** `< 1,000 ms` (< 1 s) hard SLA and `< 100 ms` interactive dashboard target per query.
- **Scale factors (from [scale_up.py](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/source/scale_up.py)):** `sample` (`1×`, `138,688` encounters), `DEFAULT_FACTOR = 4` (`554,752` encounters, `319 MB` clinical), `TRIPLE_FACTOR = 12` (`1,664,256` encounters, `935 MB` clinical). Row counts and load times logged in [row_counts.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/00_setup/row_counts.md) and [scale_up_notes.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/scale_up_notes.md).

## Method

- **Hardware / container spec:** PostgreSQL `16.16 (Debian 16.16-1.pgdg13+1)`, `cpus: 1`, `mem_limit: 1g`, `shared_buffers = 128MB`, default `work_mem = 4MB` ([source/docker-compose.yml](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/source/docker-compose.yml)). Each scale was loaded into a fresh volume (`down -v`, `up -d`) followed by `ANALYZE`.
- **What was timed:** Exact query execution via `psql` `\timing on` with output discarded (`\o /dev/null`), never wrapped in `count(*)` and never given a `LIMIT`.
- **Runs & reported figures:** **1 cold run** (restarting `source-db-1` to clear PostgreSQL `shared_buffers`) + **5 warm runs** per query via [measure.sh](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/measure.sh), saving plans to `03_measurement/plans/` and raw runs to [timings.csv](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/results/timings.csv). With `N = 5` warm runs, `Worst` is the 5th-run maximum (no synthetic p95 extrapolation).
- **How to reproduce:**
  ```bash
  03_measurement/measure.sh 01_diagnosis/sql/q2_dx_proc_pairs_asis.sql q2_asis 12 5
  03_measurement/measure.sh 02_reporting_layer/queries/q2_dx_proc_pairs_layer.sql q2_layer 12 5
  ```

## Results

| Scenario (1 cold + 5 warm) | Scale | Runs | Warm median (ms) | Cold (ms) | Worst warm (ms) | Target met (< 100 ms)? |
|---|---|---|---:|---:|---:|---|
| `q1_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 323.694 | 438.171 | 334.347 | No (`external merge` spill) |
| `q2_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 917.973 | 1228.004 | 1448.479 | No (`24.8 MB` disk sort) |
| `q3_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 292.050 | 250.944 | 316.255 | No (2× `Seq Scan` + spill) |
| `q4_asis` (`clinical.*`) | `sample` (`1×`) | 1 + 5 | 370.466 | 476.508 | 606.507 | No (`Batches: 2` + spill) |
| `q1_asis` (`clinical.*`) | `default` (`4×`) | 1 + 5 | 1932.627 | 1802.154 | 2136.441 | No (`1.93 s`) |
| `q2_asis` (`clinical.*`) | `default` (`4×`) | 1 + 5 | 6185.611 | 5511.562 | 6810.043 | No (`6.19 s`) |
| `q3_asis` (`clinical.*`) | `default` (`4×`) | 1 + 5 | 1241.072 | 1631.262 | 1507.963 | No (`1.24 s`) |
| `q4_asis` (`clinical.*`) | `default` (`4×`) | 1 + 5 | 2067.586 | 1950.991 | 2311.168 | No (`2.07 s`) |
| `q1_asis` (`clinical.*`) | `3×` (`12×`) | 1 + 5 | 5764.208 | 5851.574 | 6501.223 | No (`5.76 s`) |
| `q2_asis` (`clinical.*`) | `3×` (`12×`) | 1 + 5 | 20639.978 | 19290.172 | 22399.528 | No (**`20.64 s`**, `298 MB` sort spill) |
| `q3_asis` (`clinical.*`) | `3×` (`12×`) | 1 + 5 | 3337.859 | 3598.528 | 3498.753 | No (`3.34 s`) |
| `q4_asis` (`clinical.*`) | `3×` (`12×`) | 1 + 5 | 6046.234 | 6063.518 | 7720.973 | No (`6.05 s`) |
| `q1_layer` (indexed fact, pre-MV) | `sample` (`1×`) | 1 + 5 | 257.105 | 286.739 | 311.223 | No (`COUNT(DISTINCT)` spill) |
| `q4_layer` (indexed fact, pre-MV) | `sample` (`1×`) | 1 + 5 | 306.505 | 270.385 | 365.157 | No (`COUNT(DISTINCT)` spill) |
| **`q1_layer_agg` (`reporting.*`)** | `sample` (`1×`) | 1 + 5 | **1.532** | 2.089 | 1.839 | **Yes** |
| **`q2_layer` (`reporting.*`)** | `sample` (`1×`) | 1 + 5 | **1.109** | 1.401 | 1.780 | **Yes** |
| **`q3_layer` (`reporting.*` index only)** | `sample` (`1×`) | 1 + 5 | **8.083** | 13.151 | 8.745 | **Yes** |
| **`q4_layer_agg` (`reporting.*`)** | `sample` (`1×`) | 1 + 5 | **1.130** | 1.990 | 1.537 | **Yes** |
| **`q1_layer_agg` (`reporting.*`)** | `default` (`4×`) | 1 + 5 | **2.830** | 1.904 | 3.929 | **Yes** |
| **`q2_layer` (`reporting.*`)** | `default` (`4×`) | 1 + 5 | **1.671** | 2.057 | 2.405 | **Yes** |
| **`q3_layer` (`reporting.*` index only)** | `default` (`4×`) | 1 + 5 | **31.491** | 38.632 | 56.990 | **Yes** |
| **`q4_layer_agg` (`reporting.*`)** | `default` (`4×`) | 1 + 5 | **1.429** | 2.315 | 1.642 | **Yes** |
| **`q1_layer_agg` (`reporting.*`)** | `3×` (`12×`) | 1 + 5 | **2.892** | 2.499 | 4.929 | **Yes** |
| **`q2_layer` (`reporting.*`)** | `3×` (`12×`) | 1 + 5 | **1.300** | 2.246 | 1.934 | **Yes** |
| **`q3_layer` (`reporting.*` index only)** | `3×` (`12×`) | 1 + 5 | **82.166** | 109.794 | 117.535 | **Yes (warm < 100 ms; cold/worst ~110–118 ms)** |
| **`q4_layer_agg` (`reporting.*`)** | `3×` (`12×`) | 1 + 5 | **2.079** | 3.013 | 2.889 | **Yes** |

### C. Simpler alternative: indexes alone on a throwaway copy of `clinical`
Tested in a temporary `clinical_idx_test` schema (`sample` extract, 5 warm runs each, dropped immediately after; `clinical.*` untouched) with composite covering indexes (`encounters(admission_date, specialty_id, visit_type) INCLUDE (patient_id)`, `encounters(patient_id, admission_date, encounter_id)`, `diagnoses(encounter_id, icd10_code)`, `procedures(encounter_id, cpt_code)`, `billing(encounter_id) INCLUDE (charge_amount, paid_amount, billed_at)`):

| Question | Indexes added (`clinical_idx_test`) | Scale | Warm median (ms) | Meets `< 100 ms`? | Why |
|---|---|---|---:|---|---|
| Q1 Busyness | `ix_cit_enc_adm_spec` | `sample` | 372.731 | No | Unfiltered `GROUP BY` + `COUNT(DISTINCT)` still scans & sorts all rows |
| Q2 Dx–Proc pairs | `ix_cit_dx_enc`, `ix_cit_proc_enc` | `sample` | 1221.388 | No | Unfiltered network-wide join still materializes & sorts all pairs |
| Q3 Readmissions | `ix_cit_enc_pat_adm` | `sample` | 310.644 | No | `LEAD()` window over all patients still runs across all rows |
| Q4 Revenue | `ix_cit_bill_enc` | `sample` | 370.123 | No | Unfiltered `SUM` + `COUNT(DISTINCT)` still scans & sorts all rows |

**Verdict:** Adding indexes alone to `clinical.*` fails both technically (no speedup on unfiltered full-table aggregations) and operationally (violates *"clinical database is never touched"*, fixes none of the `payment_status`/ICD-10 errors, and leaves provider history missing).

### D. Did it hold at 3× (`4× -> 12×`)?
- **Data growth (`4×` -> `12×`):** Exactly **`3.00×`** encounters (`554,752` -> `1,664,256`), diagnoses (`1.02M` -> `3.07M`), procedures (`505k` -> `1.52M`), and billing (`546k` -> `1.64M`). At `12×`, `clinical.*` (`935 MB`) and total DB (`3,109 MB`) exceed the container's `128 MB` `shared_buffers` and `1 GB` RAM.
- **As-is degradation (`4×` -> `12×`):**
  - `q1_asis`: `1.93 s` -> `5.76 s` (`2.98×`)
  - `q2_asis`: `6.19 s` -> **`20.64 s`** (**`3.34×`**; [q2_asis_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_asis_sf12.txt) shows `Batches: 32` hash spill, `external merge Disk: 101064kB + 97768kB + 98928kB` across 3 workers, `temp read=132911 written=133366`)
  - `q3_asis`: `1.24 s` -> `3.34 s` (`2.69×`)
  - `q4_asis`: `2.07 s` -> `6.05 s` (`2.92×`)
- **Reporting layer scaling (`4×` -> `12×`):**
  - **Q1 (`2.830` -> `2.892 ms`), Q2 (`1.671` -> `1.300 ms`), Q4 (`1.429` -> `2.079 ms`):** Effectively **`O(1)` (`~1.0–1.5×`)**, because the materialized views stay fixed at `864`, `300`, and `312` rows regardless of encounter volume.
  - **Q3 (`31.491` -> `82.166 ms`, `2.61×`, fastest-degrading reporting query):** Reads `287,235` eligible inpatient rows live via `Parallel Index Only Scan` on `ix_fact_enc_readm_eligible` ([q3_layer_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_layer_sf12.txt), `Heap Fetches: 0`), scaling sub-linearly with encounter volume. While warm median stays under `100 ms` (`82.2 ms`) and `41×` faster than as-is, cold (`109.8 ms`) and worst (`117.5 ms`) touch the `100 ms` interactive target—making `agg_readmission_month_specialty` (storing numerator and denominator separately) the first planned optimization beyond `12×`.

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
| **Q1 Busyness** | 1,932.627 ms | **2.830 ms** | **683×** | 5,764.208 ms | **2.892 ms** | **1,993×** |
| **Q2 Dx–Proc pairs** | 6,185.611 ms | **1.671 ms** | **3,702×** | 20,639.978 ms | **1.300 ms** | **15,877×** |
| **Q3 Readmissions** | 1,241.072 ms | **31.491 ms** | **39×** | 3,337.859 ms | **82.166 ms** | **41×** |
| **Q4 Revenue** | 2,067.586 ms | **1.429 ms** | **1,447×** | 6,046.234 ms | **2.079 ms** | **2,908×** |

## Caveats

- **Cold-run isolation:** Restarting `source-db-1` clears PostgreSQL `shared_buffers` (`128MB`), while the host OS page cache remains warm.
- **Throwaway `clinical_idx_test` caveat:** Measured on `sample` with 5 warm runs directly via `\timing` (without container-restart cold runs) because B-tree indexes alone clearly failed to remove full-table sorts.
- **Q3 beyond `12×`:** `q3_layer` warm median holds under `100 ms` at `12×` (`82.2 ms`), but cold/worst (`110–118 ms`) already cross `100 ms`; pre-computing readmission numerator/denominator counts in `04_aggregates.sql` is the clear next step as HealthTech grows past `1.7M` encounters.
