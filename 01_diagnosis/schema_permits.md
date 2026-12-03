<!--
  WHAT GOES HERE (Learning Path topic 3 continued): run the SIX questions down source/schema.sql
  BEFORE querying any data. One line per answer, ~10 minutes. This is the spine of the findings memo.

  Then pick the 3 that worry you most and write the single query you'd run for each (do NOT run yet).
-->

# What this schema permits (reading only, no queries yet)

| # | Question | Your answer for this schema |
|---|---|---|
| 1 | Which relationships are declared? | **None.** Zero `FOREIGN KEY` (`REFERENCES`) constraints exist across all 8 tables; only the 8 integer `PRIMARY KEY`s (and zero secondary indexes) are declared. Logical links (`providers.specialty_id`, `providers.department_id`, `encounters.patient_id`/`provider_id`/`department_id`/`specialty_id`, `diagnoses.encounter_id`, `procedures.encounter_id`/`provider_id`, `billing.encounter_id`) are unenforced, allowing orphan child rows. |
| 2 | Which columns can be empty? (and what should a report do with those rows) | **Every non-PK column in all 8 tables is nullable** (no `NOT NULL` constraints anywhere). Specifically documented: `encounters.department_id` (empty before a mid-window system upgrade) and `encounters.discharge_date` (empty when an encounter was never closed). Reports must not silently drop `NULL`s via inner joins or unguarded filters: preserve totals with `LEFT JOIN` + explicit `'Unknown'`/`'Pre-upgrade'` buckets, and treat `discharge_date IS NULL` explicitly (e.g., exclude open/unclosed encounters from completed-discharge readmission denominators rather than guessing a date). |
| 3 | Which values are free text? | All `text` columns lack `CHECK` constraints, `ENUM`s, or lookup tables: `specialties.specialty_name`; `departments.department_name`, `hospital_name`; `providers.full_name`, `npi`; `patients.first_name`, `last_name`, `sex` (explicitly noted as coded differently across systems), `city`, `region`; `encounters.visit_type`, `admission_source`, `discharge_disposition`; `diagnoses.icd10_code` (hand-entered across systems), `icd10_description`; `procedures.cpt_code`, `cpt_description`; `billing.payer_type`, `payment_status`. |
| 4 | Is any fact stored twice? | Yes: (1) `encounters.specialty_id` is a front-end denormalised copy alongside `providers.specialty_id` (the provider's specialty); (2) `departments.hospital_name` is repeated on every department row alongside `hospital_id`; (3) `diagnoses.icd10_description` and `procedures.cpt_description` are repeated per row alongside `icd10_code` and `cpt_code`. |
| 5 | What is unique, and what only looks unique? | **Enforced unique:** only the 8 surrogate `PRIMARY KEY` columns (`*_id`). **Looks unique but is NOT constrained:** `providers.npi` (can be duplicated or `NULL`/blank), `patients` natural identity (`first_name`, `last_name`, `date_of_birth`, `sex`), `(patient_id, provider_id, admission_date)` on `encounters`, `(encounter_id, icd10_code)` on `diagnoses`, `specialties.specialty_name`, `departments.hospital_id`/`department_name`, and `billing.encounter_id` (multiple/duplicate bills per encounter). |
| 6 | What does the schema say about time? | No history/effective-dating exists: `providers.department_id` holds **current department only** (no history), while `encounters.department_id` only exists post-upgrade. All 8 date fields (`hired_at`, `date_of_birth`, `registered_at`, `admission_date`, `discharge_date`, `diagnosed_at`, `performed_at`, `billed_at`) are `date` (no time-of-day for same-day encounter ordering) with **no `CHECK` constraints** against inverted intervals (`discharge_date < admission_date`), future dates, or events before birth/hire/admission. |

## Top 3 worries and the query to test each

1. **Worry:** Unclosed encounters (`discharge_date IS NULL`), inverted/bad dates (`discharge_date < admission_date`), and `date`-only granularity (same-day ties) silently distort Q3 30-day readmission rates.
   **Query to run:**
   ```sql
   SELECT visit_type,
          COUNT(*) AS total_encounters,
          COUNT(*) FILTER (WHERE discharge_date IS NULL) AS null_discharge,
          COUNT(*) FILTER (WHERE discharge_date < admission_date) AS discharge_before_admission,
          COUNT(*) FILTER (WHERE admission_date > CURRENT_DATE OR discharge_date > CURRENT_DATE) AS future_dates
   FROM clinical.encounters
   GROUP BY visit_type
   ORDER BY total_encounters DESC;
   ```

2. **Worry:** Free-text coding drift (especially hand-entered `icd10_code` case/spaces/dots in Q2 and `visit_type`/`payment_status` in Q1/Q4) plus `encounters.specialty_id` vs. `providers.specialty_id` disagreement silently split categories and misattribute specialty volume/revenue.
   **Query to run:**
   ```sql
   SELECT COUNT(*) AS raw_distinct_icd10,
          COUNT(DISTINCT UPPER(REPLACE(BTRIM(icd10_code), '.', ''))) AS normalised_distinct_icd10
   FROM (SELECT DISTINCT icd10_code FROM clinical.diagnoses) d;

   SELECT COUNT(*) AS comparable_rows,
          COUNT(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM p.specialty_id) AS specialty_mismatches
   FROM clinical.encounters e
   JOIN clinical.providers p ON p.provider_id = e.provider_id;
   ```

3. **Worry:** Missing historical department tracking (`providers.department_id` overwritten with current only + `encounters.department_id` NULL before the upgrade) and unenforced FKs (orphans in `encounters` and `billing`) cause lost attribution and silent row/revenue drops on inner joins.
   **Query to run:**
   ```sql
   SELECT DATE_TRUNC('month', admission_date)::date AS adm_month,
          COUNT(*) AS encounters,
          COUNT(department_id) AS with_dept_id,
          ROUND(100.0 * COUNT(department_id) / COUNT(*), 2) AS pct_populated
   FROM clinical.encounters
   GROUP BY 1
   ORDER BY 1;
   ```

<!-- Reminder: not everything that looks wrong is wrong. For each suspect, ask: what does it cost
     if left exactly as is? If "nothing", say so; fixing it earns no marks. -->
