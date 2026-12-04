# Provider department history: how much is recoverable?

## Summary (3 lines, numbers)
1. **Partially recoverable — never complete before `2025-07-01`:** Post-upgrade encounter history (`2025-07-01`–`2026-08-31`, `81,254` encounters, `58.6%` of sample extract) is **100% directly observable** at encounter grain (`encounters.department_id`) and reveals `29` of `318` providers (`9.12%`) moved departments, leaving `3,649 / 81,106` (`4.50%`) post-upgrade encounters misattributed by `providers.department_id`.
2. **Pre-upgrade (`2024-09-01`–`2025-06-30`, `57,434` encounters, `41.4%`) has zero direct department evidence** (`0` populated encounter or procedure departments). Backward extension from the first post-upgrade observation adds only `+5.50` percentage points over the naive `providers.department_id` baseline in a 6-month hold-out (`98.19%` [`34,182 / 34,811`] vs. `92.69%` [`32,267 / 34,811`] baseline, driven by the `289` non-moving providers; among the `n = 29` movers, accuracy rises from `19.72%` [`625 / 3,169`] to `80.15%` [`2,540 / 3,169`]).
3. **Extrapolating a 6-month hold-out across a 10-month blind gap carries Low–Medium confidence:** Any transfer completed before `2025-07-01` (or round-trip inside the gap) is lost for good—all `318` providers were hired before the upgrade (`2013-09-25`–`2024-07-29`), and `28` providers (`5,134` pre-upgrade encounters) already show a different first post-upgrade department than their current `providers.department_id`.

## What the source stores
- Per [source/schema.sql](../source/schema.sql#L26), `clinical.providers.department_id` stores **current department only**—every transfer overwrites the previous value with no history or effective-date table.
- Across all `318` valid providers, `providers.department_id` matches `100.00%` (`318 / 318`) of providers' most recent post-upgrade encounter (`2026-08-31` window end) and final month's dominant department, confirming `providers.department_id` is actively overwritten as moves occur.

## Evidence available
Measured via [recover_probe.sql](sql/recover_probe.sql):
1. **`clinical.encounters.department_id`:** Clean step cut-off on **`2025-07-01`**:
   - Pre-upgrade (`2024-09-01`–`2025-06-30`): `57,434` encounters (`57,342` valid `provider_id`, `92` orphan), `0` populated (`0.00%`).
   - Post-upgrade (`2025-07-01`–`2026-08-31`): `81,254` encounters (`81,106` valid `provider_id`, `148` orphan across `140` distinct orphan IDs), `81,254` populated (`100.00%`).
2. **`clinical.procedures.provider_id`:** Joins back to `encounters`, yielding `0 / 52,244` pre-upgrade procedures with a populated encounter `department_id` (no extra pre-upgrade signal).
3. **`clinical.providers.hired_at`:** Ranges from `2013-09-25` to `2024-07-29` (all `318` providers were hired before the extract window and before `2025-07-01`). `12` providers are `active = false`, though all `318` have both pre-upgrade and post-upgrade encounters.
4. **Post-upgrade cross-department patterns:** Monthly profiling of the `29` multi-department providers shows clean home-department transfers (with occasional `1–2`/month cross-coverage visits). Every single provider's final monthly dominant department matches `providers.department_id` (`0 / 318` disagreements).

## Reconstruction method
Implemented in [21_load_dim_provider_type2.sql](../02_reporting_layer/load/21_load_dim_provider_type2.sql) and [24_load_fact_encounter.sql](../02_reporting_layer/load/24_load_fact_encounter.sql):
1. **Encounter-level truth post-upgrade:** `fact_encounter.department_sk` records the exact `encounters.department_id` captured on each post-upgrade encounter (preserving cross-coverage visits accurately) and `-1` (`Unknown / Pre-upgrade`) before `2025-07-01`.
2. **Provider SCD Type 2 timeline (`dim_provider`):**
   - **Post-upgrade (`>= 2025-07-01`):** Consecutive months with the same dominant encounter `department_id` form contiguous, non-overlapping `[valid_from, valid_to]` spells (`history_source = 'observed_from_encounters'`).
   - **Pre-upgrade (`< 2025-07-01`):** Extends each provider's first-observed post-upgrade dominant department backwards from `LEAST(hired_at, 2024-09-01)` to `2025-06-30`, explicitly flagged `history_source = 'inferred_from_first_observed'`.
   - **Going forward:** Nightly ETL compares `staging.providers.department_id` against `dim_provider` (`is_current = true` via `IS DISTINCT FROM`), closing the prior row at `refresh_date - 1` and inserting a new current row (`history_source = 'etl_change'`).
   - **As-of lookup:** `fact_encounter.provider_sk` joins `dim_provider` where `admission_date BETWEEN valid_from AND valid_to` (`0` out-of-range lookups verified).

## Validation (hold-out test and accuracy)
To measure backward-inference accuracy empirically, we hid `encounters.department_id` for the first 6 post-upgrade months (`2025-07-01`–`2025-12-31`, `34,811` encounters) and predicted each encounter's department using only data from `>= 2026-01-01` (vs. naive `providers.department_id`):

| Segment (`2025-07-01`..`2025-12-31`, 6-month hold-out) | Hold-out encounters | Naive `providers.department_id` baseline | Backward extension from first-observed `>= 2026-01-01` | Gain over baseline |
|---|---:|---:|---:|---:|
| Non-movers (`289` providers, `90.9%` of staff) | 31,642 | 100.00% (`31,642 / 31,642`) | 100.00% (`31,642 / 31,642`) | +0.00 pp |
| Post-upgrade movers (`n = 29` providers, `9.1%` of staff) | 3,169 | 19.72% (`625 / 3,169`) | **80.15%** (`2,540 / 3,169`) | +60.43 pp |
| **All valid providers (`318`)** | **34,811** | **92.69%** (`32,267 / 34,811`) | **98.19%** (`34,182 / 34,811`) | **+5.50 pp** |

- **Why confidence is NOT overstated:** The overall `98.19%` figure is dominated by the `289` non-moving providers (`90.9%` of encounters), and the naive baseline already scores `92.69%`. The mover improvement (`80.15%`) rests on a small sample of `n = 29` observed movers (only `28` where rules differ pre-upgrade, `5,134` pre-upgrade encounters) and tests a **6-month** lookback (`2025-07-01`–`2025-12-31`), whereas applying it to `2024-09-01`–`2025-06-30` extrapolates across **10 months**—so unrecorded pre-`2025-07-01` transfers remain unmeasurable.

## What is lost for good
- **Pre-`2025-07-01` transfers:** Any provider who transferred into the department we first see on `2025-07-01` (or completed a round-trip transfer between `hired_at` and `2025-06-30`) leaves zero trace in `clinical.*`.
- **Exact day vs. month transfer precision for overlapping transitions:** Where a provider has `1–2` cross-cover encounters during a transition month, monthly mode captures the home-department transfer month cleanly on `dim_provider`, while exact encounter-level department sits in `fact_encounter.department_sk` post-upgrade (`NULL`/`-1` pre-upgrade).
- **Orphan-provider encounters:** `240` encounters (`92` pre-upgrade, `148` post-upgrade) lack a valid `provider_id` in `clinical.providers` and map to `provider_sk = -1` (though post-upgrade ones still retain `fact_encounter.department_sk`).
- **Pre-launch move timing resolution:** Going forward, SCD Type 2 detects changes on the nightly refresh date (`refresh_date`), not the exact HR effective timestamp, unless the clinical system adds a `department_changed_at` field.

## Confidence by period

| Period | Providers affected | Recoverable? | Method | Accuracy measured | Confidence |
|---|---|---|---|---|---|
| Pre-hire to `2024-08-31` (outside extract) | 318 (`hired_at` `2013-09-25`..`2024-07-29`) | **Lost** | None (before extract window) | Unmeasurable | **None / Lost** |
| `2024-09-01` – `2025-06-30` (10-month pre-upgrade gap) | 318 (`57,342` valid-provider enc.) | **Inferred only** | Backward extension of first post-upgrade dept (`inferred_from_first_observed`) | `98.19%` (`34,182 / 34,811`) vs. `92.69%` baseline on 6-mo hold-out (`80.15%`, `2,540 / 3,169` on `n=29` movers); **10-mo extrapolation unverified** | **Low–Medium** (Low for movers/long gaps; Medium for non-movers) |
| `2025-07-01` – `2026-08-31` (post-upgrade) | 318 (`81,106` valid-provider enc.) | **Yes (recovered)** | Direct `encounters.department_id` + monthly-mode SCD2 spells (`observed_from_encounters`) | `100%` observed at encounter grain | **High** |
| `2026-09-01` onward (ongoing refreshes) | All active/new providers | **Yes (tracked)** | Nightly SCD Type 2 diff on `providers.department_id` + `encounters.department_id` | Exact to nightly refresh cadence (1-day resolution) | **High** |

## Consequence for compliance reports
1. **Report `history_source` alongside historical department numbers:** Any pre-`2025-07-01` compliance slice by provider department must carry the disclaimer that department assignments are *inferred* (`inferred_from_first_observed`) and cannot detect transfers completed prior to `2025-07-01`.
2. **Never join historical facts to `is_current = true`:** All reporting queries needing provider department history must join via `fact_encounter.provider_sk` (as-of `admission_date`)—and for post-upgrade encounter location, `fact_encounter.department_sk` is exact even during cross-coverage shifts.
3. **Operational capture going forward:** Keeping the nightly SCD Type 2 refresh ([21_load_dim_provider_type2.sql](../02_reporting_layer/load/21_load_dim_provider_type2.sql)) running without gaps preserves every transfer from this point onward; if HR/clinical adds a `department_effective_date` column later, `21_load_dim_provider_type2.sql` can use that exact date instead of `refresh_date`.
