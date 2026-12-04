# ADR-003: Selective pre-computation — partial index for Q3, concurrent materialized views for Q1, Q2, and Q4

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

Dr. Mensah needs all four reports fast enough to pull up mid-meeting (*`< 1,000 ms`* operating SLA declared against the Evalu8 brief's qualitative interactive goal) on a `1 CPU / 1 GB RAM / 128MB shared_buffers` PostgreSQL 16 server. Following the *"measure first, aggregate second"* rule, we indexed the star schema (`03_indexes.sql`) and measured Q1–Q4 against the unaggregated fact/bridge tables across **`sample` (`1×`), `default` (`4×`, `554,752` encounters), and `3×` (`12×`, `1,664,256` encounters)** via [measure.sh](../03_measurement/measure.sh):

| Query | `4×` As-is warm med (ms) | `4×` No-MV star warm med (ms) | `12×` No-MV star warm med (ms) | Plan bottleneck without MVs (`12×`) | With selective pre-computation (`12×` warm med / cold) |
|---|---:|---:|---:|---|---|
| Q1 Busyness | 2082.363 | 1883.726 (`q1_layer`) | 6070.561 (`q1_layer`) | `Sort` + `external merge Disk: 71608kB` for `COUNT(DISTINCT)` | **2.589 ms** / 3.049 ms (`q1_layer_agg`) |
| Q2 Dx–Proc pairs | 6423.888 | 6995.075 (`q2_layer_nomv`) | 17651.358 (`q2_layer_nomv`) | `~312 MB` external merge + `Batches: 16` across two bridges | **1.474 ms** / 2.366 ms (`q2_layer`) |
| Q3 Readmissions | 1578.971 | **31.491** (`q3_layer`) | **87.164** (`q3_layer`) | **No disk spill** — `Parallel Index Only Scan` on `ix_fact_enc_readm_eligible` | *(no MV needed; cold `119.246 ms`, worst `134.922 ms`)* |
| Q4 Revenue | 2318.666 | 1342.860 (`q4_layer`) | 5454.535 (`q4_layer`) | `~75 MB` external merge across 3 workers for `COUNT(DISTINCT)` | **2.144 ms** / 2.283 ms (`q4_layer_agg`) |

## Decision

Use **indexes alone** on `fact_encounter` for **Q3** (`ix_fact_enc_readm_eligible` partial index + pre-computed row flags), and maintain **three `MATERIALIZED VIEW`s refreshed `CONCURRENTLY`** (`agg_encounters_month_specialty_visit`, `agg_dx_proc_pair_counts`, `agg_revenue_month_specialty`) for **Q1, Q2, and Q4** because PostgreSQL forces temp-disk sorts on `COUNT(DISTINCT ...)` and cross-bridge joins under default `4 MB` `work_mem`.

## Alternatives considered

### Alternative A: Indexes only on all four queries (no materialized views)

- **How it would work:** Serve Q1, Q2, Q3, and Q4 directly off `fact_encounter`, `fact_billing`, and the bridges.
- **Why it is attractive:** Zero staleness and nothing extra to refresh or reconcile.
- **Why rejected:** Measured across `1×`, `4×`, and `12×`, Q1 (`257 ms -> 1.88 s -> 6.07 s`), Q2 (`6.995 s` at `4×` -> `17.651 s` at `12×`), and Q4 (`307 ms -> 1.34 s -> 5.45 s`) all spill `24–312 MB` per query to temp disk under `4 MB` `work_mem` and breach `< 1,000 ms` at both `4×` and `12×`. Q3 alone stayed well under `1,000 ms` (`31.491 ms` at `4×`, `87.164 ms` warm median / `134.922 ms` worst at `12×`) via partial index, so Q3 stays on the fact table.

### Alternative B: Indexes only on `clinical.*` (team proposal)

- **How it would work:** Add indexes directly on the `clinical` schema instead of building a reporting layer.
- **Why it is attractive:** Avoids building ETL scripts or extra tables.
- **Why rejected:** Violates the brief's non-negotiable constraint (*"the clinical database is never touched"*), still cannot fix `payment_status` contradictions, ICD-10 dot drift, or missing provider history, and produced no measurable change on our throwaway-copy `clinical_idx_test` benchmarks at `1×`, `4×`, and `12×` (`4×`: `Q1 2.06 s`, `Q2 7.04 s`, `Q3 1.85 s`, `Q4 2.52 s`; `12×`: `Q1 7.37 s`, `Q2 24.28 s`, `Q3 4.58 s`, `Q4 7.54 s` warm medians). Even after `ANALYZE`, the planner ignored the covering indexes on Q1, Q2, and Q4 (`Seq Scan` / `Parallel Seq Scan`), while Q3's `Index Scan` still walked all `555k`–`1.66M` rows for `LEAD()`; differences vs. unindexed `clinical.*` sit inside run-to-run noise (see [measurement_report.md](../03_measurement/measurement_report.md)).

### Alternative C: Manually maintained summary tables (delete/insert windows)

- **How it would work:** Replace materialized views with regular summary tables refreshed by window `DELETE` + `INSERT`.
- **Why it is attractive:** Faster incremental refresh for single-month changes.
- **Why rejected:** `distinct_patients` in Q1 and `distinct_encounters` in Q4 are non-additive across slices, and `agg_dx_proc_pair_counts` is global network-wide (`300` rows); `REFRESH MATERIALIZED VIEW CONCURRENTLY` with unique indexes gives non-blocking reads in 3 lines of SQL without custom incremental distinct-count logic.

## Consequences

- **What this buys:** Sub-4 ms warm / sub-5 ms worst performance for Q1, Q2, and Q4 across `1×`–`12×`, plus `31.491 ms` (`4×`) and `87.164 ms` warm median (`119.246 ms` cold, `134.922 ms` worst at `12×`) for Q3—all well within `< 1,000 ms` with non-blocking concurrent refreshes and safe non-additive denominators (`distinct_patients`, `readmission_rate_pct`).
- **What this costs:** Minimal incremental MV storage (`352 kB` at `1×` across all 3 MVs + unique indexes; full reporting schema is `120 MB` at `1×`, `473 MB` at `4×`, `1,425 MB` at `12×`), slightly longer nightly refresh in [30_refresh_aggregates.sql](../02_reporting_layer/load/30_refresh_aggregates.sql), and up to 24h staleness between nightly 02:00 UTC runs.
- **What it costs the client if I am wrong:** If step `30_refresh_aggregates.sql` fails after step `24`, MVs temporarily lag `fact_encounter`/`fact_billing` until re-run (`refresh_runbook.md` recovery steps and `idempotence_test.sql` detect any delta immediately).
- **What would make me revisit this:** Q3 at `12×` already crosses an aspirational `100 ms` bar on cold (`119.2 ms`) and worst (`134.9 ms`) runs; if HealthTech grows past `12×` or mandates strict `< 100 ms` everywhere, add `agg_readmission_month_specialty` storing numerator and denominator separately. Likewise, revisit MVs if `REFRESH MATERIALIZED VIEW CONCURRENTLY` approaches an acceptable off-peak batch window.

## What this survives

- **Constrained hardware & growth:** Replacing `138k`-row sorts with `300`–`864`-row MV scans and a `24k`-row `Index Only Scan` keeps meeting latency near-constant even as raw encounter tables scale 3×+.
- **Concurrent meeting reads:** Plain `REFRESH MATERIALIZED VIEW` acquires an `ACCESS EXCLUSIVE` lock that stalls readers; using `CONCURRENTLY` with `UNIQUE` indexes allows live dashboard reads during refresh.
