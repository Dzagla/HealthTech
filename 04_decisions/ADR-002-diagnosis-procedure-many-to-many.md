# ADR-002: Separate unweighted encounter bridges with `COUNT(DISTINCT)` and pre-computed pair aggregate for diagnosis–procedure co-occurrence

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

An encounter can have multiple diagnoses (`255,612` rows across `138,688` encounters, including `2,100` duplicate `(encounter_id, norm_icd10_code)` rows) and multiple procedures (`126,377` rows). Q2 asks *"What conditions and treatments go together?"* while Q4 asks *"Where does the money come from?"*. Joining `fact_billing` directly across both `diagnoses` and `procedures` creates a Cartesian cross-product per encounter:

```sql
-- Proof query run against reporting.* (sample extract):
SELECT ROUND(SUM(fb.charge_amount), 2) AS true_total_charged,
       COUNT(*) AS billing_rows,
       (SELECT COUNT(*) FROM reporting.fact_billing fb2
        JOIN reporting.bridge_encounter_diagnosis bd ON bd.encounter_sk = fb2.encounter_sk
        JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = fb2.encounter_sk) AS cross_product_rows,
       (SELECT ROUND(SUM(fb2.charge_amount), 2) FROM reporting.fact_billing fb2
        JOIN reporting.bridge_encounter_diagnosis bd ON bd.encounter_sk = fb2.encounter_sk
        JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = fb2.encounter_sk) AS inflated_charged_if_joined
FROM reporting.fact_billing fb;
```
- **Observed proof result:** True `fact_billing` = `136,612` rows and **`$265,274,207.01`** charged; joining through both bridges inflates to `235,882` rows and **`$461,378,978.74`** (+73.9% phantom revenue).

## Decision

Model diagnoses and procedures as two separate unweighted bridge tables (`reporting.bridge_encounter_diagnosis` deduplicated per `(encounter_sk, diagnosis_sk)` and `reporting.bridge_encounter_procedure` per `(encounter_sk, procedure_sk)`), keep financial measures isolated in `reporting.fact_billing`, and answer Q2 via `COUNT(DISTINCT encounter_sk)` materialised in `reporting.agg_dx_proc_pair_counts`.

## Alternatives considered

### Alternative A: Primary diagnosis only (`is_primary = true`)

- **How it would work:** Keep only one primary diagnosis per encounter directly on `fact_encounter` instead of a diagnosis bridge.
- **Why it is attractive:** Eliminates one many-to-many bridge entirely.
- **Why rejected:** Loses ~47% of clinical diagnoses (`121k+` secondary diagnoses), violates Q2's *"conditions and treatments go together"* requirement, and still breaks on the `1,515` encounters that have `2+` rows flagged `is_primary = true`.

### Alternative B: Weighted bridge allocation (`weight = 1 / count_of_diagnoses`)

- **How it would work:** Assign fractional weights summing to `1.0` per encounter on `bridge_encounter_diagnosis` so `SUM(charge_amount * weight)` allocates revenue to conditions.
- **Why it is attractive:** Allows slicing Q4 revenue by diagnosis without exceeding the grand total.
- **Why rejected:** Equal-split allocation (`1/N`) is an unapproved business rule—charging a major surgery equally to hypertension and a surgical diagnosis creates arbitrary numbers nobody agreed to, and Q4 only asks for revenue by **specialty** × month.

### Alternative C: Live two-bridge join without `agg_dx_proc_pair_counts`

- **How it would work:** Query `bridge_encounter_diagnosis` × `bridge_encounter_procedure` directly on every Q2 dashboard load.
- **Why it is attractive:** One fewer materialized view to refresh.
- **Why rejected:** Even at sample scale, the as-is three-table join spilled `~24.8 MB` (`13184 kB + 11664 kB`) to disk in `917.973 ms` (`1,228.004 ms` cold) and grows super-linearly with diagnoses × procedures per encounter at default and 3× scale.

## Consequences

- **What this buys:** Q4 never touches bridges (`$265,274,207.01` exact), Q2 collapses `37` dotted/undotted ICD-10 variants to `20` canonical codes (`C50.911` + `C50911` -> `C50911`, surfacing `C50911` + `96413` at `1,619` encounters), and Q2 executes in `1.109 ms` warm (`1.401 ms` cold) without double-counting. Analysts can still filter encounters by diagnosis/procedure via `EXISTS` on the bridges without inflating `fact_encounter` or `fact_billing` totals.
- **What this costs:** `48 MB` combined for both bridge tables + indexes (`96 kB` for `agg_dx_proc_pair_counts`), and extra load time in [23_load_bridges.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/23_load_bridges.sql).
- **What it costs the client if I am wrong:** If an analyst manually joins `fact_billing` directly to `bridge_encounter_diagnosis` without `EXISTS`, revenue still double-counts (must document and restrict analyst templates).
- **What would make me revisit this:** If leadership later requests *"revenue by primary diagnosis"* with an approved clinical weighting rule (which can be added as a `weight` column on `bridge_encounter_diagnosis` without changing `fact_encounter` or `fact_billing`).

## What this survives

- **How columns are labelled:** Q2 output column is explicitly named `encounters_where_both_occurred` ([q2_dx_proc_pairs_layer.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/queries/q2_dx_proc_pairs_layer.sql)) so leadership knows co-occurrence is not causation, while Q4 stays strictly isolated on `fact_billing`.
- **Growth:** `agg_dx_proc_pair_counts` stays bounded by distinct code pairs (`~300` rows) even as encounter volume grows 3× or 10×.
