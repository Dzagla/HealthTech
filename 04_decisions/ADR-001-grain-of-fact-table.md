# ADR-001: Central fact grain is one row per clinical encounter, with billing separated to one row per billing line

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

Leadership requires four core reports from `clinical.*` (per the Evalu8 brief):
1. **Q1 (Busyness):** encounter volumes and distinct patients by specialty × month × visit type.
2. **Q2 (Co-occurrence):** diagnosis × procedure pairs across encounters.
3. **Q3 (Readmissions):** 30-day readmission rates by specialty per discharge.
4. **Q4 (Revenue):** monthly billed (`charge_amount`) and collected (`paid_amount`) revenue by specialty.

`clinical.encounters` has `138,688` rows, `clinical.diagnoses` has `255,612` rows (`1.84`/encounter), `clinical.procedures` has `126,377` rows, and `clinical.billing` has `136,612` rows (`421` encounters have 2 bills and `311` bills are orphans with no matching `encounter_id`). You can roll up a fine grain, never drill down from a coarse one, and mixing grains in one fact table causes silent double counting.

## Decision

One row of `reporting.fact_encounter` represents **one clinical encounter** (`encounter_id`), while money is stored separately in `reporting.fact_billing` where one row represents **one billing line item** (`billing_id`), sharing conformed `dim_date` and `dim_specialty` dimensions.

## Alternatives considered

### Alternative A: One row per specialty × month × visit type (coarse summary fact)

- **How it would work:** Store only pre-aggregated monthly counts by specialty and visit type as the central table.
- **Why it is attractive:** Very small table and fast Q1/Q4 lookups with minimal ETL.
- **Why rejected:** Cannot compute Q3 30-day patient-level readmission timelines, cannot link diagnosis × procedure co-occurrence (Q2), cannot track provider department history (Constraint 4), and fails any future drill-down by patient, provider, or length of stay.

### Alternative B: One row per encounter × diagnosis (or encounter × diagnosis × procedure)

- **How it would work:** Denormalise diagnosis (and/or procedure) rows directly into the central fact table.
- **Why it is attractive:** Answers Q2 without bridge tables.
- **Why rejected:** Multiplies encounter counts by `~1.84×` and billing amounts by `~1.74×` (`265.27M` inflates to `461.38M` if joined across both bridges), breaking Q1, Q3, and Q4 unless every analyst remembers `COUNT(DISTINCT)` and de-duplication tricks.

### Alternative C: Encounter grain with rolled-up `total_charged` / `total_paid` columns on `fact_encounter`

- **How it would work:** Sum `clinical.billing` per `encounter_id` onto `fact_encounter` instead of creating `fact_billing`.
- **Why it is attractive:** Keeps a single fact table.
- **Why rejected:** Loses `payer_type` and line-level `billed_at` detail, and **silently drops or forces fake encounters for the `311` orphan billing rows** (`636,177.56` charged in `clinical.billing`) that have no matching `encounter_id`.

## Consequences

- **What this buys:** Every table has one unambiguous grain; Q1 and Q3 read `fact_encounter` cleanly, Q4 reads `fact_billing` without bridge multiplication (reconciling penny-for-penny with `265,274,207.01` charged and `183,612,932.65` paid; currency not declared in source schema), and Q2 uses dedicated bridges (`ADR-002`).
- **What this costs:** Maintaining two fact tables (`fact_encounter` `32 MB`, `fact_billing` `32 MB` incl. indexes) and two bridge tables (`48 MB` combined), plus enforcing FK load order (`24` before `23`).
- **What it costs the client if I am wrong:** Because the grain is atomic (`encounter_id` and `billing_id`), any coarser summary can be derived without rebuilding `fact_encounter`; only sub-encounter timestamp events (e.g., hourly ICU vitals) would exceed this grain.
- **What would make me revisit this:** If HealthTech later requires procedure-level revenue attribution (`charge_amount` per CPT code) when source billing lacks procedure FKs, or intra-day encounter timestamps become available.

## What this survives

- **Change-request test:** Suppose Dr. Mensah asks *"What is the 30-day readmission rate and average length of stay by patient age band and payer type for diabetic (`E119`) inpatient stays?"*
  - **Absorbed with zero schema rebuild:** Join `fact_encounter` -> `dim_patient` (using de-identified `age_band` — no plaintext names/DOB PII exposed to `reporting_reader`) + `fact_billing` (`payer_type`, or `EXISTS` on `bridge_encounter_diagnosis` for `E119`), using existing `length_of_stay_days` and `is_readmitted_30d`.
- **What this grain cannot answer:** Event order within the same calendar day (source dates have no timestamps) or line-item attribution of a single bill to a specific diagnosis/procedure.
- **Evidence:** Q1 (`1.532 ms`), Q2 (`1.109 ms`), Q3 (`8.083 ms`), Q4 (`1.130 ms`) warm medians on sample extract (`timings.csv`).
