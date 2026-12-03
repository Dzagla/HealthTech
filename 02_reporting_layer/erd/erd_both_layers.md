<!--
  DELIVERABLE 2a: ONE ERD spanning the SOURCE system (clinical.*) and the REPORTING design (reporting.*).
  Crow's Foot Mermaid diagram showing source -> reporting lineage, grain statements, and deliberate denormalisations.
  (Source half details match 01_diagnosis/erd_source.md and source/schema.sql.)
-->

# Combined ERD: Source (`clinical.*`) & Reporting Layer (`reporting.*`)

```mermaid
erDiagram
  %% === SOURCE LAYER (clinical.* - read-only) ===
  CLINICAL_SPECIALTIES {
    int specialty_id PK
    text specialty_name
  }
  CLINICAL_DEPARTMENTS {
    int department_id PK
    text department_name
    int hospital_id
    text hospital_name
  }
  CLINICAL_PROVIDERS {
    int provider_id PK
    text full_name
    int specialty_id
    int department_id
    text npi
    boolean active
    date hired_at
  }
  CLINICAL_PATIENTS {
    int patient_id PK
    text first_name
    text last_name
    date date_of_birth
    text sex
    text city
    text region
    date registered_at
  }
  CLINICAL_ENCOUNTERS {
    int encounter_id PK
    int patient_id
    int provider_id
    int department_id
    text visit_type
    date admission_date
    date discharge_date
    text admission_source
    text discharge_disposition
    int specialty_id
  }
  CLINICAL_DIAGNOSES {
    int diagnosis_id PK
    int encounter_id
    text icd10_code
    text icd10_description
    boolean is_primary
    date diagnosed_at
  }
  CLINICAL_PROCEDURES {
    int procedure_id PK
    int encounter_id
    text cpt_code
    text cpt_description
    date performed_at
    int provider_id
  }
  CLINICAL_BILLING {
    int billing_id PK
    int encounter_id
    numeric charge_amount
    text payer_type
    date billed_at
    numeric paid_amount
    text payment_status
  }

  CLINICAL_SPECIALTIES ||--o{ CLINICAL_PROVIDERS : "logical FK (0 orphans)"
  CLINICAL_DEPARTMENTS ||--o{ CLINICAL_PROVIDERS : "logical FK (0 orphans; current only)"
  CLINICAL_PATIENTS ||--o{ CLINICAL_ENCOUNTERS : "logical FK (95 orphans)"
  CLINICAL_PROVIDERS ||--o{ CLINICAL_ENCOUNTERS : "logical FK (240 orphans)"
  CLINICAL_DEPARTMENTS |o--o{ CLINICAL_ENCOUNTERS : "logical FK (57434 NULL pre-upgrade)"
  CLINICAL_SPECIALTIES ||--o{ CLINICAL_ENCOUNTERS : "logical FK (denorm copy)"
  CLINICAL_ENCOUNTERS ||--o{ CLINICAL_DIAGNOSES : "logical FK (0 orphans)"
  CLINICAL_ENCOUNTERS ||--o{ CLINICAL_PROCEDURES : "logical FK (0 orphans)"
  CLINICAL_PROVIDERS ||--o{ CLINICAL_PROCEDURES : "logical FK (0 orphans)"
  CLINICAL_ENCOUNTERS ||--o{ CLINICAL_BILLING : "logical FK (311 orphans)"

  %% === REPORTING LAYER (reporting.* - star schema) ===
  DIM_DATE {
    int date_key PK
    date full_date UK
    smallint year_num
    smallint quarter_num
    smallint month_num
    date month_start_date
    text month_name
    smallint iso_week
    smallint day_of_week
    text day_name
    boolean is_weekend
    smallint fiscal_year
    smallint fiscal_quarter
  }
  DIM_SPECIALTY {
    int specialty_sk PK
    int specialty_id UK
    text specialty_name
  }
  DIM_DEPARTMENT {
    int department_sk PK
    int department_id UK
    text department_name
    int hospital_id
    text hospital_name
  }
  DIM_PATIENT {
    int patient_sk PK
    int patient_id UK
    text first_name
    text last_name
    date date_of_birth
    text sex_raw
    text sex_standard
    text city
    text region
    date registered_at
    boolean is_suspected_duplicate
    text canonical_person_key
  }
  DIM_PROVIDER {
    int provider_sk PK
    int provider_id
    text full_name
    text npi
    int specialty_id
    text specialty_name
    int department_id
    text department_name
    int hospital_id
    text hospital_name
    boolean active
    date hired_at
    date valid_from
    date valid_to
    boolean is_current
    text history_source
  }
  DIM_VISIT_TYPE {
    int visit_type_sk PK
    text visit_type_code UK
    text visit_type_label
  }
  DIM_DIAGNOSIS {
    int diagnosis_sk PK
    text norm_icd10_code UK
    text icd10_description
  }
  DIM_PROCEDURE {
    int procedure_sk PK
    text norm_cpt_code UK
    text cpt_description
  }
  FACT_ENCOUNTER {
    bigint encounter_sk PK
    int encounter_id UK
    int admission_date_key FK
    int discharge_date_key FK
    int patient_sk FK
    int provider_sk FK
    int department_sk FK
    int specialty_sk FK
    int visit_type_sk FK
    date admission_date
    date discharge_date
    text admission_source
    text discharge_disposition
    boolean is_open_encounter
    boolean has_invalid_dates
    boolean is_eligible_readm_index
    boolean is_readmitted_30d
    int days_to_next_encounter
    int length_of_stay_days
    boolean specialty_matches_provider
  }
  FACT_BILLING {
    bigint billing_sk PK
    int billing_id UK
    int encounter_id
    bigint encounter_sk FK
    int billed_date_key FK
    int specialty_sk FK
    text payer_type
    text payment_status_raw
    boolean is_orphan_encounter
    boolean is_exact_duplicate_suspect
    numeric charge_amount
    numeric paid_amount
  }
  BRIDGE_ENCOUNTER_DIAGNOSIS {
    bigint encounter_sk PK,FK
    int diagnosis_sk PK,FK
    boolean is_primary
    int raw_occurrence_count
  }
  BRIDGE_ENCOUNTER_PROCEDURE {
    bigint encounter_sk PK,FK
    int procedure_sk PK,FK
    int procedure_count
    date first_performed_date
  }
  AGG_DX_PROC_PAIR_COUNTS {
    int diagnosis_sk
    text norm_icd10_code
    text icd10_description
    int procedure_sk
    text norm_cpt_code
    text cpt_description
    bigint encounter_count
  }
  AGG_ENCOUNTERS_MONTH_SPECIALTY_VISIT {
    date adm_month
    int specialty_sk
    text specialty_name
    int visit_type_sk
    text visit_type
    bigint encounter_count
    bigint distinct_patients
  }
  AGG_REVENUE_MONTH_SPECIALTY {
    date billing_month
    int specialty_sk
    text specialty_name
    bigint billing_rows
    bigint distinct_encounters
    numeric billed_revenue_charged
    numeric collected_revenue_paid
  }

  %% Star schema relationships (all enforced by foreign keys)
  DIM_DATE ||--o{ FACT_ENCOUNTER : "admission_date_key / discharge_date_key"
  DIM_PATIENT ||--o{ FACT_ENCOUNTER : "has (Unknown -1)"
  DIM_PROVIDER ||--o{ FACT_ENCOUNTER : "as-of admission_date (SCD2)"
  DIM_DEPARTMENT ||--o{ FACT_ENCOUNTER : "encounter dept (Unknown -1)"
  DIM_SPECIALTY ||--o{ FACT_ENCOUNTER : "conformed specialty"
  DIM_VISIT_TYPE ||--o{ FACT_ENCOUNTER : "visit type"

  DIM_DATE ||--o{ FACT_BILLING : "billed_date_key"
  DIM_SPECIALTY ||--o{ FACT_BILLING : "conformed specialty"
  FACT_ENCOUNTER |o--o{ FACT_BILLING : "0..1 encounter (NULL for orphans)"

  FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "encounter_sk"
  DIM_DIAGNOSIS ||--o{ BRIDGE_ENCOUNTER_DIAGNOSIS : "diagnosis_sk"
  FACT_ENCOUNTER ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "encounter_sk"
  DIM_PROCEDURE ||--o{ BRIDGE_ENCOUNTER_PROCEDURE : "procedure_sk"

  %% Source -> Reporting lineage flows (via reporting_staging.*)
  CLINICAL_SPECIALTIES ||..|| DIM_SPECIALTY : "ETL lineage (10 -> 22)"
  CLINICAL_DEPARTMENTS ||..|| DIM_DEPARTMENT : "ETL lineage (10 -> 22)"
  CLINICAL_PATIENTS ||..|| DIM_PATIENT : "ETL lineage + sex clean (10 -> 22)"
  CLINICAL_PROVIDERS ||..|{ DIM_PROVIDER : "ETL lineage + SCD2 backfill (10 -> 21)"
  CLINICAL_DIAGNOSES ||..|{ DIM_DIAGNOSIS : "ETL lineage + ICD10 norm (10 -> 22)"
  CLINICAL_PROCEDURES ||..|{ DIM_PROCEDURE : "ETL lineage + CPT norm (10 -> 22)"
  CLINICAL_ENCOUNTERS ||..|| FACT_ENCOUNTER : "ETL lineage + as-of lookup (10 -> 24)"
  CLINICAL_BILLING ||..|| FACT_BILLING : "ETL lineage (10 -> 24)"
```

## Grain statements (one sentence each)
- `reporting.fact_encounter`: one row = one clinical encounter from `clinical.encounters` (including encounters with orphan patient/provider IDs or pre-upgrade `NULL` departments, mapped to `-1` Unknown dimension members).
- `reporting.fact_billing`: one row = one billing line item from `clinical.billing` (kept at billing-line grain separate from `fact_encounter` so money is never multiplied by diagnosis/procedure bridges and orphan bills remain reconcilable).
- `reporting.bridge_encounter_diagnosis`: one row = one distinct normalised ICD-10 diagnosis recorded on an encounter (collapsing duplicate raw diagnosis rows on the same encounter into `raw_occurrence_count`).
- `reporting.bridge_encounter_procedure`: one row = one distinct normalised CPT procedure performed during an encounter.
- `reporting.agg_dx_proc_pair_counts`: one row = one network-wide `(norm_icd10_code, norm_cpt_code)` combination with the count of distinct encounters in which both co-occurred.
- `reporting.agg_encounters_month_specialty_visit`: one row = one `(month, specialty, visit_type)` summary storing `encounter_count` and non-additive `distinct_patients`.
- `reporting.agg_revenue_month_specialty`: one row = one `(month, specialty)` revenue summary storing `billing_rows`, `distinct_encounters`, `billed_revenue_charged`, and `collected_revenue_paid`.

## Deliberate denormalisations

| Where | What is copied | What keeps it in step | What happens on disagreement |
|---|---|---|---|
| `reporting.dim_department` | `hospital_name` copied alongside `hospital_id` (instead of snowflaking `dim_hospital`) | Type 1 `ON CONFLICT (department_id) DO UPDATE` in [22_load_dim_other.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/22_load_dim_other.sql) overwrites from `clinical.departments` every refresh | Verified 0 contradictions in sample (`hospital_id -> hospital_name` 1:1); if a future source row renames a hospital inconsistently, `dim_department` mirrors `clinical.departments` directly until source is corrected |
| `reporting.dim_provider` | `specialty_name`, `department_name`, and `hospital_name` copied onto each provider SCD2 version | Initial backfill and Type 1 sync in [21_load_dim_provider_type2.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/21_load_dim_provider_type2.sql) refresh descriptive labels on `is_current` rows | Historical expired rows preserve the department name/ID at that point in time; conformed reporting queries join `dim_specialty` / `dim_department` via `fact_encounter` SKs |
| `reporting.fact_encounter` | Pre-computed `is_eligible_readm_index`, `is_readmitted_30d`, `days_to_next_encounter`, `length_of_stay_days`, `admission_date`, `discharge_date` | Re-evaluated over `stg_encounters` inside [24_load_fact_encounter.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/24_load_fact_encounter.sql) on every refresh | `fact_encounter` is the single source of truth in `reporting.*`; re-running a wider/full window updates right-censored edge flags as new encounters arrive |
| `reporting.agg_dx_proc_pair_counts`, `agg_encounters_month_specialty_visit`, `agg_revenue_month_specialty` | Materialised views caching Q2 co-occurrence, Q1 distinct-patient busyness, and Q4 monthly specialty revenue | Refreshed concurrently by [30_refresh_aggregates.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/02_reporting_layer/load/30_refresh_aggregates.sql) immediately after `23_load_bridges.sql` inside the same refresh run | If step 30 fails while step 23/24 succeeded, aggregates stay consistent with the prior run until re-run; reconciliation test in `tests/idempotence_test.sql` checks aggregate totals against facts/bridges |
