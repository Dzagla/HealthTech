# ADR-003: Selective pre-computation — partial index for Q3, concurrent materialized views for Q1, Q2, and Q4

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

Dr. Mensah needs all four reports fast enough to pull up mid-meeting on a `1 CPU / 1 GB RAM / 128MB shared_buffers` PostgreSQL 16 server ([lab_brief.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/lab_brief.md#L48-L85)). Following the *"measure first, aggregate second"* rule, we first indexed the star schema (`03_indexes.sql`) and measured Q1–Q4 against the fact/bridge tables on the `sample` extract (`138,688` encounters) via [measure.sh](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/measure.sh):

| Query | As-is warm median (ms) | Indexed fact table warm median (ms) | Plan bottleneck on indexed fact table | After MV warm median (ms) | Cold (ms) |
|---|---:|---:|---|---:|---:|
| Q1 Busyness | 323.694 | 257.105 (`q1_layer`) | `Sort` + `external merge Disk: 5976kB` for `COUNT(DISTINCT patient_sk)` | **1.532** (`q1_layer_agg`) | 2.089 |
| Q2 Dx–Proc pairs | 917.973 | *(skipped: as-is spilled 24.8 MB)* | Cross-product `Sort` across two bridges | **1.109** (`q2_layer`) | 1.401 |
| Q3 Readmissions | 292.050 | **8.083** (`q3_layer`) | **None** — `Index Only Scan` on `ix_fact_enc_readm_eligible`, `Heap Fetches: 0` | *(no MV needed)* | 13.151 |
| Q4 Revenue | 370.466 | 306.505 (`q4_layer`) | `Sort` + `external merge Disk: 6248kB` for `COUNT(DISTINCT encounter_id)` | **1.130** (`q4_layer_agg`) | 1.990 |

## Decision

Use **indexes alone** on `fact_encounter` for **Q3** (`ix_fact_enc_readm_eligible` partial index + pre-computed row flags), and maintain **three `MATERIALIZED VIEW`s refreshed `CONCURRENTLY`** (`agg_encounters_month_specialty_visit`, `agg_dx_proc_pair_counts`, `agg_revenue_month_specialty`) for **Q1, Q2, and Q4** because PostgreSQL forces temp-disk sorts on `COUNT(DISTINCT ...)` and cross-bridge joins under default `4 MB` `work_mem`.

## Alternatives considered

### Alternative A: Indexes only on all four queries (no materialized views)

- **How it would work:** Serve Q1, Q2, Q3, and Q4 directly off `fact_encounter`, `fact_billing`, and the bridges.
- **Why it is attractive:** Zero staleness and nothing extra to refresh or reconcile.
- **Why rejected:** Measured `q1_layer` (`257 ms`) and `q4_layer` (`306 ms`) already spilled `~6 MB` per query to temp disk at sample scale due to `COUNT(DISTINCT)` sorting; at default and 3× scale on `1` CPU / `1 GB`, those spills grow multiple times worse. Q3 alone passed cleanly (`8.083 ms`, `Heap Fetches: 0`) via partial index, so Q3 stays on the fact table.

### Alternative B: Indexes only on `clinical.*` (team proposal)

- **How it would work:** Add indexes directly on the `clinical` schema instead of building a reporting layer.
- **Why it is attractive:** Avoids building ETL scripts or extra tables.
- **Why rejected:** Violates the brief's non-negotiable constraint (*"the clinical database is never touched"*), still cannot fix `payment_status` contradictions, ICD-10 dot drift, or missing provider history, and failed our throwaway-copy `clinical_idx_test` benchmark (`Q1: 372.731 ms`, `Q2: 1221.388 ms`, `Q3: 310.644 ms`, `Q4: 370.123 ms` warm medians—unfiltered aggregations still scan and sort all rows; see [measurement_report.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/measurement_report.md)).

### Alternative C: Manually maintained summary tables (delete/insert windows)

- **How it would work:** Replace materialized views with regular summary tables refreshed by window `DELETE` + `INSERT`.
- **Why it is attractive:** Faster incremental refresh for single-month changes.
- **Why rejected:** `distinct_patients` in Q1 and `distinct_encounters` in Q4 are non-additive across slices, and `agg_dx_proc_pair_counts` is global network-wide (`300` rows); `REFRESH MATERIALIZED VIEW CONCURRENTLY` with unique indexes gives non-blocking reads in 3 lines of SQL without custom incremental distinct-count logic.

## Consequences

- **What this buys:** Sub-15 ms cold and sub-9 ms warm performance across all four executive questions with zero temp-disk spills during meetings, non-blocking concurrent refreshes, and non-additive `distinct_patients` / `readmission_rate_pct` safely represented (Q1 stores `distinct_patients` at exact reported grain; Q3 computes numerator & denominator live from `ix_fact_enc_readm_eligible`).
- **What this costs:** Minimal storage (`352 kB` total across all 3 MVs and their unique indexes: `192 kB` + `96 kB` + `64 kB`; fact/bridge indexes add `~65 MB`), slightly longer nightly refresh in [30_refresh_aggregates.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/30_refresh_aggregates.sql), and up to 24h staleness between nightly 02:00 UTC runs.
- **What it costs the client if I am wrong:** If step `30_refresh_aggregates.sql` fails after step `24`, MVs temporarily lag `fact_encounter`/`fact_billing` until re-run (`refresh_runbook.md` recovery steps and `idempotence_test.sql` detect any delta immediately).
- **What would make me revisit this:** If `REFRESH MATERIALIZED VIEW CONCURRENTLY` exceeds the nightly batch window at 3×+ scale (switch to monthly partitioned summary tables) or if Q3's `ix_fact_enc_readm_eligible` scan exceeds ~50 ms at 3× scale (add `agg_readmission_month_specialty` storing numerator and denominator separately).

## What this survives

- **Constrained hardware & growth:** Replacing `138k`-row sorts with `300`–`864`-row MV scans and a `24k`-row `Index Only Scan` keeps meeting latency near-constant even as raw encounter tables scale 3×+.
- **Concurrent meeting reads:** Plain `REFRESH MATERIALIZED VIEW` acquires an `ACCESS EXCLUSIVE` lock that stalls readers; using `CONCURRENTLY` with `UNIQUE` indexes allows live dashboard reads during refresh.
