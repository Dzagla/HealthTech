-- LOAD 23: Many-to-many bridge tables (diagnosis & procedure per encounter).
-- Must run AFTER 24_load_fact_encounter.sql because bridge tables enforce FKs to fact_encounter(encounter_sk).
-- Unweighted bridges (ADR-002): Q2 counts DISTINCT encounters; Q4 reads fact_billing directly so money
-- is never multiplied across bridge rows.
-- Collapses duplicate (encounter_id, norm_icd10_code) rows (2,100 in sample) into raw_occurrence_count.

\if :{?window_start}
\else
\set window_start '1900-01-01'
\endif
\if :{?window_end}
\else
\set window_end '9999-12-31'
\endif

BEGIN;

-- 1. bridge_encounter_diagnosis
WITH dedup_dx AS (
    SELECT fe.encounter_sk,
           COALESCE(dd.diagnosis_sk, -1) AS diagnosis_sk,
           BOOL_OR(sd.is_primary) AS is_primary,
           COUNT(*)::integer AS raw_occurrence_count
    FROM reporting_staging.stg_diagnoses sd
    JOIN reporting.fact_encounter fe
      ON fe.encounter_id = sd.encounter_id
    LEFT JOIN reporting.dim_diagnosis dd
      ON dd.norm_icd10_code = sd.norm_icd10_code
    WHERE fe.admission_date BETWEEN DATE :'window_start' AND DATE :'window_end'
    GROUP BY fe.encounter_sk, COALESCE(dd.diagnosis_sk, -1)
)
INSERT INTO reporting.bridge_encounter_diagnosis (
    encounter_sk, diagnosis_sk, is_primary, raw_occurrence_count
)
SELECT encounter_sk, diagnosis_sk, is_primary, raw_occurrence_count
FROM dedup_dx
ON CONFLICT (encounter_sk, diagnosis_sk) DO UPDATE
SET is_primary           = EXCLUDED.is_primary,
    raw_occurrence_count = EXCLUDED.raw_occurrence_count
WHERE reporting.bridge_encounter_diagnosis.is_primary IS DISTINCT FROM EXCLUDED.is_primary
   OR reporting.bridge_encounter_diagnosis.raw_occurrence_count IS DISTINCT FROM EXCLUDED.raw_occurrence_count;

-- 2. bridge_encounter_procedure
WITH dedup_proc AS (
    SELECT fe.encounter_sk,
           COALESCE(dp.procedure_sk, -1) AS procedure_sk,
           COUNT(*)::integer AS procedure_count,
           MIN(sp.performed_at) AS first_performed_date
    FROM reporting_staging.stg_procedures sp
    JOIN reporting.fact_encounter fe
      ON fe.encounter_id = sp.encounter_id
    LEFT JOIN reporting.dim_procedure dp
      ON dp.norm_cpt_code = sp.norm_cpt_code
    WHERE fe.admission_date BETWEEN DATE :'window_start' AND DATE :'window_end'
    GROUP BY fe.encounter_sk, COALESCE(dp.procedure_sk, -1)
)
INSERT INTO reporting.bridge_encounter_procedure (
    encounter_sk, procedure_sk, procedure_count, first_performed_date
)
SELECT encounter_sk, procedure_sk, procedure_count, first_performed_date
FROM dedup_proc
ON CONFLICT (encounter_sk, procedure_sk) DO UPDATE
SET procedure_count      = EXCLUDED.procedure_count,
    first_performed_date = EXCLUDED.first_performed_date
WHERE reporting.bridge_encounter_procedure.procedure_count IS DISTINCT FROM EXCLUDED.procedure_count
   OR reporting.bridge_encounter_procedure.first_performed_date IS DISTINCT FROM EXCLUDED.first_performed_date;

COMMIT;

ANALYZE reporting.dim_diagnosis;
ANALYZE reporting.dim_procedure;
ANALYZE reporting.bridge_encounter_diagnosis;
ANALYZE reporting.bridge_encounter_procedure;
