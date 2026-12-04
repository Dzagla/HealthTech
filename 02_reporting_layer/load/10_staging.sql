-- LOAD 10: Staging. Single read-only pass from clinical.* into UNLOGGED reporting_staging.* tables.
-- Uses UNLOGGED tables for fast WAL-free rebuilds across the multi-step refresh without touching clinical.*.
-- Cleaning rules trace directly to 01_diagnosis/findings_memo.md (F-01 through F-07).

BEGIN;

DROP TABLE IF EXISTS reporting_staging.stg_specialties;
CREATE UNLOGGED TABLE reporting_staging.stg_specialties AS
SELECT specialty_id,
       BTRIM(specialty_name) AS specialty_name
FROM clinical.specialties;

DROP TABLE IF EXISTS reporting_staging.stg_departments;
CREATE UNLOGGED TABLE reporting_staging.stg_departments AS
SELECT department_id,
       BTRIM(department_name) AS department_name,
       hospital_id,
       BTRIM(hospital_name) AS hospital_name
FROM clinical.departments;

DROP TABLE IF EXISTS reporting_staging.stg_providers;
CREATE UNLOGGED TABLE reporting_staging.stg_providers AS
SELECT provider_id,
       BTRIM(full_name) AS full_name,
       specialty_id,
       department_id,
       BTRIM(npi) AS npi,
       COALESCE(active, true) AS active,
       hired_at
FROM clinical.providers;

-- Standardise 10-way sex drift (F-05) and compute de-identified age_band + one-way person hash (no plaintext name/DOB stored in reporting.*).
DROP TABLE IF EXISTS reporting_staging.stg_patients;
CREATE UNLOGGED TABLE reporting_staging.stg_patients AS
WITH cleaned AS (
    SELECT patient_id,
           EXTRACT(YEAR FROM date_of_birth)::smallint AS birth_year,
           CASE
               WHEN date_of_birth IS NULL THEN 'Unknown'
               WHEN EXTRACT(YEAR FROM AGE(DATE '2026-08-31', date_of_birth)) < 18 THEN '0-17'
               WHEN EXTRACT(YEAR FROM AGE(DATE '2026-08-31', date_of_birth)) < 35 THEN '18-34'
               WHEN EXTRACT(YEAR FROM AGE(DATE '2026-08-31', date_of_birth)) < 50 THEN '35-49'
               WHEN EXTRACT(YEAR FROM AGE(DATE '2026-08-31', date_of_birth)) < 65 THEN '50-64'
               ELSE '65+'
           END AS age_band,
           sex AS sex_raw,
           CASE UPPER(BTRIM(COALESCE(sex, '')))
               WHEN 'F' THEN 'F'
               WHEN 'FEMALE' THEN 'F'
               WHEN '2' THEN 'F'
               WHEN 'M' THEN 'M'
               WHEN 'MALE' THEN 'M'
               WHEN '1' THEN 'M'
               ELSE 'Unknown'
           END AS sex_standard,
           BTRIM(city) AS city,
           BTRIM(region) AS region,
           registered_at,
           ENCODE(SHA256(CONVERT_TO(
               LOWER(BTRIM(COALESCE(first_name, ''))) || '|' ||
               LOWER(BTRIM(COALESCE(last_name, ''))) || '|' ||
               COALESCE(date_of_birth::text, ''),
               'UTF8'
           )), 'hex') AS canonical_person_hash
    FROM clinical.patients
)
SELECT *,
       (COUNT(*) OVER (PARTITION BY canonical_person_hash) > 1) AS is_suspected_duplicate
FROM cleaned;

DROP TABLE IF EXISTS reporting_staging.stg_encounters;
CREATE UNLOGGED TABLE reporting_staging.stg_encounters AS
SELECT e.encounter_id,
       e.patient_id,
       e.provider_id,
       e.department_id,
       COALESCE(NULLIF(LOWER(BTRIM(e.visit_type)), ''), 'unknown') AS visit_type_code,
       e.admission_date,
       e.discharge_date,
       COALESCE(NULLIF(LOWER(BTRIM(e.admission_source)), ''), 'unknown') AS admission_source,
       COALESCE(NULLIF(LOWER(BTRIM(e.discharge_disposition)), ''), 'unknown') AS discharge_disposition,
       e.specialty_id,
       (e.discharge_date IS NULL) AS is_open_encounter,
       (e.discharge_date IS NOT NULL AND e.discharge_date < e.admission_date) AS has_invalid_dates,
       (p.patient_id IS NULL) AS is_orphan_patient,
       (pr.provider_id IS NULL) AS is_orphan_provider,
       (p.patient_id IS NOT NULL AND e.admission_date < p.date_of_birth) AS is_pre_dob
FROM clinical.encounters e
LEFT JOIN clinical.patients p ON p.patient_id = e.patient_id
LEFT JOIN clinical.providers pr ON pr.provider_id = e.provider_id;

-- Normalise hand-entered ICD-10 dot variants (F-03: C50.911 & C50911 -> C50911).
DROP TABLE IF EXISTS reporting_staging.stg_diagnoses;
CREATE UNLOGGED TABLE reporting_staging.stg_diagnoses AS
SELECT d.diagnosis_id,
       d.encounter_id,
       d.icd10_code AS raw_icd10_code,
       COALESCE(NULLIF(UPPER(REPLACE(BTRIM(d.icd10_code), '.', '')), ''), 'UNKNOWN') AS norm_icd10_code,
       COALESCE(NULLIF(BTRIM(d.icd10_description), ''), 'Unknown') AS icd10_description,
       COALESCE(d.is_primary, false) AS is_primary,
       d.diagnosed_at
FROM clinical.diagnoses d;

DROP TABLE IF EXISTS reporting_staging.stg_procedures;
CREATE UNLOGGED TABLE reporting_staging.stg_procedures AS
SELECT pc.procedure_id,
       pc.encounter_id,
       COALESCE(NULLIF(UPPER(BTRIM(pc.cpt_code)), ''), 'UNKNOWN') AS norm_cpt_code,
       COALESCE(NULLIF(BTRIM(pc.cpt_description), ''), 'Unknown') AS cpt_description,
       pc.performed_at,
       pc.provider_id
FROM clinical.procedures pc;

-- Preserve all billing lines including orphans and flag exact-row duplicate suspects (F-01).
DROP TABLE IF EXISTS reporting_staging.stg_billing;
CREATE UNLOGGED TABLE reporting_staging.stg_billing AS
WITH base AS (
    SELECT b.billing_id,
           b.encounter_id,
           COALESCE(b.charge_amount, 0.00)::numeric(12,2) AS charge_amount,
           COALESCE(NULLIF(LOWER(BTRIM(b.payer_type)), ''), 'unknown') AS payer_type,
           b.billed_at,
           COALESCE(b.paid_amount, 0.00)::numeric(12,2) AS paid_amount,
           COALESCE(NULLIF(LOWER(BTRIM(b.payment_status)), ''), 'unknown') AS payment_status_raw,
           (e.encounter_id IS NULL) AS is_orphan_encounter
    FROM clinical.billing b
    LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id
)
SELECT *,
       (COUNT(*) OVER (
           PARTITION BY encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status_raw
       ) > 1) AS is_exact_duplicate_suspect
FROM base;

-- Quarantine / audit detected source anomalies into reporting.etl_reject idempotently.
INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.encounters', encounter_id::text, 'orphan_patient_id',
       jsonb_build_object('patient_id', patient_id, 'admission_date', admission_date)
FROM reporting_staging.stg_encounters
WHERE is_orphan_patient
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.encounters', encounter_id::text, 'orphan_provider_id',
       jsonb_build_object('provider_id', provider_id, 'admission_date', admission_date)
FROM reporting_staging.stg_encounters
WHERE is_orphan_provider
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.encounters', encounter_id::text, 'discharge_before_admission',
       jsonb_build_object('admission_date', admission_date, 'discharge_date', discharge_date)
FROM reporting_staging.stg_encounters
WHERE has_invalid_dates
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.encounters', encounter_id::text, 'admission_before_patient_dob',
       jsonb_build_object('patient_id', patient_id, 'admission_date', admission_date)
FROM reporting_staging.stg_encounters
WHERE is_pre_dob
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.billing', billing_id::text, 'orphan_encounter_id',
       jsonb_build_object('encounter_id', encounter_id, 'charge_amount', charge_amount, 'paid_amount', paid_amount)
FROM reporting_staging.stg_billing
WHERE is_orphan_encounter
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

INSERT INTO reporting.etl_reject (source_table, source_pk, reason, payload)
SELECT 'clinical.billing', billing_id::text, 'negative_charge_amount',
       jsonb_build_object('encounter_id', encounter_id, 'charge_amount', charge_amount)
FROM reporting_staging.stg_billing
WHERE charge_amount < 0
ON CONFLICT (source_table, source_pk, reason) DO NOTHING;

COMMIT;
