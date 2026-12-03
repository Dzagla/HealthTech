# ADR-004: Track provider department history with SCD Type 2 on `dim_provider` and as-of encounter lookups

- **Status:** Accepted
- **Date:** 2026-12-03
- **Decision owner:** Analytics Engineering (HealthTech Analytics Engagement)

## Context

Compliance requires historical reports to reflect **where a provider worked at the time of the encounter, not today** ([lab_brief.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/lab_brief.md#L95-L101)). However, `clinical.providers.department_id` stores only the provider's current department (`0%` history), while `clinical.encounters.department_id` was added in a system upgrade on `2025-07-01` (`0%` populated before `2025-07-01`, `100%` populated from `2025-07-01` onward). Post-upgrade data shows `29` of `318` providers (`9.12%`) moved departments, causing `3,649` of `81,106` (`4.50%`) post-upgrade encounters to disagree with `providers.department_id`.

## Decision

Implement **SCD Type 2** on `reporting.dim_provider` using closed inclusive `[valid_from, valid_to]` date ranges (`old.valid_to = new.valid_from - 1`), `is_current` + partial unique index `uq_dim_provider_current`, a `btree_gist` exclusion constraint (`ex_dim_provider_no_overlap`) forbidding overlapping ranges, a `history_source` provenance column, and **as-of `admission_date` lookup** (`admission_date BETWEEN valid_from AND valid_to`) into `fact_encounter.provider_sk`—while also storing `fact_encounter.department_sk` from `encounters.department_id` for exact post-upgrade visit-level department truth.

## Alternatives considered

### Alternative A: SCD Type 1 (overwrite `providers.department_id` on `dim_provider`)

- **How it would work:** Keep one row per `provider_id` updated in place on each refresh.
- **Why it is attractive:** Simplest ETL and smallest dimension (`318` rows).
- **Why rejected:** Directly violates Compliance Constraint 4—retroactively rewrites past encounters whenever a provider transfers (`4.50%` post-upgrade error today and growing every year).

### Alternative B: SCD Type 0 (freeze initial department) or fact-only `department_sk`

- **How it would work:** Never track provider-level versions; rely solely on `encounters.department_id`.
- **Why it is attractive:** Zero SCD Type 2 logic.
- **Why rejected:** Leaves all `57,434` pre-`2025-07-01` encounters with no provider department attribution and breaks provider-tenure/transfer analytics (cannot ask *"what happened before vs. after Dr. X transferred?"*).

### Alternative C: Daily snapshot / separate provider-history audit table

- **How it would work:** Store `(provider_id, snapshot_date, department_id)` rows every night or maintain a separate Type 2 bridge joined at query time.
- **Why it is attractive:** Avoids surrogate-key lookups during fact load.
- **Why rejected:** Daily snapshots explode row count (`318 × days` vs. `666` SCD2 rows) and force range joins on every dashboard query instead of a clean single-key `fact_encounter.provider_sk = dim_provider.provider_sk` equality join.

## Consequences

- **What this buys:** Immutable historical attribution via `fact_encounter.provider_sk`, zero-gap/zero-overlap guarantees enforced by `EXCLUDE USING gist` and `uq_dim_provider_current`, idempotent ongoing change detection ([21_load_dim_provider_type2.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/21_load_dim_provider_type2.sql)), and honest provenance (`history_source` distinguishing `observed_from_encounters`, `inferred_from_first_observed`, `etl_change`, and `current_snapshot`).
- **What this costs:** `dim_provider` grows from `318` to `666` rows (`120 kB` table + `136 kB` indexes = `288 kB` total), plus a slightly slower as-of range lookup (`ix_dim_provider_lookup`) during `24_load_fact_encounter.sql`. Ongoing transfers are detected at nightly refresh resolution (`valid_from = refresh_date`) unless the source system adds an HR effective date.
- **What it costs the client if I am wrong:** If a provider transfers multiple times between two refreshes or transferred prior to `2025-07-01`, pre-`2025-07-01` or intra-day intermediate moves are missed; storing `fact_encounter.department_sk` independently mitigates this for post-upgrade encounters.
- **What would make me revisit this:** If HR/clinical systems add a `department_effective_date` timestamp (switch `valid_from` in `21_load_dim_provider_type2.sql` from `refresh_date` to `department_effective_date`), or if providers routinely hold simultaneous permanent split-appointments across two departments (requiring a weighted provider-department bridge).

## What this survives

- **Recoverability summary (from [recoverability.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/07_provider_history/recoverability.md)):**
  - `2025-07-01` onward (`81,106` valid-provider encounters): **High confidence** (`100%` observed directly on encounters; `29` movers reconstructed cleanly via monthly dominant department spells).
  - `2024-09-01` – `2025-06-30` (`57,342` valid-provider encounters): **Medium confidence (inferred)** via backward extension of first-observed post-upgrade department (`98.19%` overall / `80.15%` mover accuracy in 6-month hold-out validation vs. `92.69%` / `19.72%` using current `providers.department_id`).
  - Pre-`2025-07-01` completed transfers & pre-extract hire period (`2013`–`2024-08`): **Lost for good** (`0` direct evidence).
