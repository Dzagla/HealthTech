-- LOAD 22: Remaining Type 1 dimensions + Unknown (-1) members, in fixed table order.
-- Order: dim_specialty -> dim_department -> dim_patient -> dim_visit_type -> dim_diagnosis -> dim_procedure.

BEGIN;

-- 1. dim_specialty (Type 1)
INSERT INTO reporting.dim_specialty (specialty_sk, specialty_id, specialty_name)
VALUES (-1, -1, 'Unknown')
ON CONFLICT (specialty_id) DO NOTHING;

INSERT INTO reporting.dim_specialty (specialty_id, specialty_name)
SELECT specialty_id, COALESCE(specialty_name, 'Unknown')
FROM reporting_staging.stg_specialties
ON CONFLICT (specialty_id) DO UPDATE
SET specialty_name = EXCLUDED.specialty_name
WHERE reporting.dim_specialty.specialty_name IS DISTINCT FROM EXCLUDED.specialty_name;

-- 2. dim_department (Type 1; hospital_name denormalised)
INSERT INTO reporting.dim_department (department_sk, department_id, department_name, hospital_id, hospital_name)
VALUES (-1, -1, 'Unknown / Pre-upgrade', NULL, 'Unknown')
ON CONFLICT (department_id) DO NOTHING;

INSERT INTO reporting.dim_department (department_id, department_name, hospital_id, hospital_name)
SELECT department_id,
       COALESCE(department_name, 'Unknown'),
       hospital_id,
       COALESCE(hospital_name, 'Unknown')
FROM reporting_staging.stg_departments
ON CONFLICT (department_id) DO UPDATE
SET department_name = EXCLUDED.department_name,
    hospital_id     = EXCLUDED.hospital_id,
    hospital_name   = EXCLUDED.hospital_name
WHERE reporting.dim_department.department_name IS DISTINCT FROM EXCLUDED.department_name
   OR reporting.dim_department.hospital_id IS DISTINCT FROM EXCLUDED.hospital_id
   OR reporting.dim_department.hospital_name IS DISTINCT FROM EXCLUDED.hospital_name;

-- 3. dim_patient (Type 1; standardises sex drift and flags suspected duplicate patient_ids)
INSERT INTO reporting.dim_patient (
    patient_sk, patient_id, first_name, last_name, date_of_birth,
    sex_raw, sex_standard, city, region, registered_at,
    is_suspected_duplicate, canonical_person_key
)
VALUES (
    -1, -1, 'Unknown', 'Patient', NULL,
    NULL, 'Unknown', NULL, NULL, NULL,
    false, 'unknown'
)
ON CONFLICT (patient_id) DO NOTHING;

INSERT INTO reporting.dim_patient (
    patient_id, first_name, last_name, date_of_birth,
    sex_raw, sex_standard, city, region, registered_at,
    is_suspected_duplicate, canonical_person_key
)
SELECT patient_id, first_name, last_name, date_of_birth,
       sex_raw, sex_standard, city, region, registered_at,
       is_suspected_duplicate, canonical_person_key
FROM reporting_staging.stg_patients
ON CONFLICT (patient_id) DO UPDATE
SET first_name             = EXCLUDED.first_name,
    last_name              = EXCLUDED.last_name,
    date_of_birth          = EXCLUDED.date_of_birth,
    sex_raw                = EXCLUDED.sex_raw,
    sex_standard           = EXCLUDED.sex_standard,
    city                   = EXCLUDED.city,
    region                 = EXCLUDED.region,
    registered_at          = EXCLUDED.registered_at,
    is_suspected_duplicate = EXCLUDED.is_suspected_duplicate,
    canonical_person_key   = EXCLUDED.canonical_person_key
WHERE reporting.dim_patient.first_name IS DISTINCT FROM EXCLUDED.first_name
   OR reporting.dim_patient.last_name IS DISTINCT FROM EXCLUDED.last_name
   OR reporting.dim_patient.date_of_birth IS DISTINCT FROM EXCLUDED.date_of_birth
   OR reporting.dim_patient.sex_raw IS DISTINCT FROM EXCLUDED.sex_raw
   OR reporting.dim_patient.sex_standard IS DISTINCT FROM EXCLUDED.sex_standard
   OR reporting.dim_patient.city IS DISTINCT FROM EXCLUDED.city
   OR reporting.dim_patient.region IS DISTINCT FROM EXCLUDED.region
   OR reporting.dim_patient.registered_at IS DISTINCT FROM EXCLUDED.registered_at
   OR reporting.dim_patient.is_suspected_duplicate IS DISTINCT FROM EXCLUDED.is_suspected_duplicate
   OR reporting.dim_patient.canonical_person_key IS DISTINCT FROM EXCLUDED.canonical_person_key;

-- 4. dim_visit_type (Type 1)
INSERT INTO reporting.dim_visit_type (visit_type_sk, visit_type_code, visit_type_label)
VALUES (-1, 'unknown', 'Unknown')
ON CONFLICT (visit_type_code) DO NOTHING;

INSERT INTO reporting.dim_visit_type (visit_type_code, visit_type_label)
SELECT DISTINCT visit_type_code, INITCAP(visit_type_code)
FROM reporting_staging.stg_encounters
WHERE visit_type_code <> 'unknown'
ON CONFLICT (visit_type_code) DO UPDATE
SET visit_type_label = EXCLUDED.visit_type_label
WHERE reporting.dim_visit_type.visit_type_label IS DISTINCT FROM EXCLUDED.visit_type_label;

-- 5. dim_diagnosis (Type 1 canonical normalised ICD-10 code)
INSERT INTO reporting.dim_diagnosis (diagnosis_sk, norm_icd10_code, icd10_description)
VALUES (-1, 'UNKNOWN', 'Unknown Diagnosis')
ON CONFLICT (norm_icd10_code) DO NOTHING;

INSERT INTO reporting.dim_diagnosis (norm_icd10_code, icd10_description)
SELECT norm_icd10_code, MIN(icd10_description)
FROM reporting_staging.stg_diagnoses
WHERE norm_icd10_code <> 'UNKNOWN'
GROUP BY norm_icd10_code
ON CONFLICT (norm_icd10_code) DO UPDATE
SET icd10_description = EXCLUDED.icd10_description
WHERE reporting.dim_diagnosis.icd10_description IS DISTINCT FROM EXCLUDED.icd10_description;

-- 6. dim_procedure (Type 1 canonical CPT code)
INSERT INTO reporting.dim_procedure (procedure_sk, norm_cpt_code, cpt_description)
VALUES (-1, 'UNKNOWN', 'Unknown Procedure')
ON CONFLICT (norm_cpt_code) DO NOTHING;

INSERT INTO reporting.dim_procedure (norm_cpt_code, cpt_description)
SELECT norm_cpt_code, MIN(cpt_description)
FROM reporting_staging.stg_procedures
WHERE norm_cpt_code <> 'UNKNOWN'
GROUP BY norm_cpt_code
ON CONFLICT (norm_cpt_code) DO UPDATE
SET cpt_description = EXCLUDED.cpt_description
WHERE reporting.dim_procedure.cpt_description IS DISTINCT FROM EXCLUDED.cpt_description;

COMMIT;
