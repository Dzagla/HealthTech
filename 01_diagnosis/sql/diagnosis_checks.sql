-- DATA DIAGNOSIS PROBES (read-only, against clinical.*). One block per hypothesis from schema_permits.md.
-- For every probe record: the number, the denominator, and what it would do to Q1-Q4 if ignored.
-- Rank by RISK in findings_memo.md: (wrongness of a leadership number) x (how many rows) x (how silently).
-- Remember: some oddities are deliberate/harmless. If a finding costs nothing left alone, say so; do not "fix" it.
SET search_path TO clinical, public;

-- === A. Referential integrity (no FKs declared) =========================================
SELECT 'A. Referential integrity' AS section;

WITH checks AS (
    SELECT 'encounters.patient_id -> patients' AS relationship,
           COUNT(*) AS total_rows,
           COUNT(*) FILTER (WHERE e.patient_id IS NULL) AS null_fk_rows,
           COUNT(*) FILTER (WHERE e.patient_id IS NOT NULL AND p.patient_id IS NULL) AS orphan_rows
    FROM encounters e
    LEFT JOIN patients p ON p.patient_id = e.patient_id
    UNION ALL
    SELECT 'encounters.provider_id -> providers',
           COUNT(*),
           COUNT(*) FILTER (WHERE e.provider_id IS NULL),
           COUNT(*) FILTER (WHERE e.provider_id IS NOT NULL AND pr.provider_id IS NULL)
    FROM encounters e
    LEFT JOIN providers pr ON pr.provider_id = e.provider_id
    UNION ALL
    SELECT 'encounters.department_id -> departments',
           COUNT(*),
           COUNT(*) FILTER (WHERE e.department_id IS NULL),
           COUNT(*) FILTER (WHERE e.department_id IS NOT NULL AND d.department_id IS NULL)
    FROM encounters e
    LEFT JOIN departments d ON d.department_id = e.department_id
    UNION ALL
    SELECT 'encounters.specialty_id -> specialties',
           COUNT(*),
           COUNT(*) FILTER (WHERE e.specialty_id IS NULL),
           COUNT(*) FILTER (WHERE e.specialty_id IS NOT NULL AND s.specialty_id IS NULL)
    FROM encounters e
    LEFT JOIN specialties s ON s.specialty_id = e.specialty_id
    UNION ALL
    SELECT 'providers.specialty_id -> specialties',
           COUNT(*),
           COUNT(*) FILTER (WHERE pr.specialty_id IS NULL),
           COUNT(*) FILTER (WHERE pr.specialty_id IS NOT NULL AND s.specialty_id IS NULL)
    FROM providers pr
    LEFT JOIN specialties s ON s.specialty_id = pr.specialty_id
    UNION ALL
    SELECT 'providers.department_id -> departments',
           COUNT(*),
           COUNT(*) FILTER (WHERE pr.department_id IS NULL),
           COUNT(*) FILTER (WHERE pr.department_id IS NOT NULL AND d.department_id IS NULL)
    FROM providers pr
    LEFT JOIN departments d ON d.department_id = pr.department_id
    UNION ALL
    SELECT 'diagnoses.encounter_id -> encounters',
           COUNT(*),
           COUNT(*) FILTER (WHERE di.encounter_id IS NULL),
           COUNT(*) FILTER (WHERE di.encounter_id IS NOT NULL AND e.encounter_id IS NULL)
    FROM diagnoses di
    LEFT JOIN encounters e ON e.encounter_id = di.encounter_id
    UNION ALL
    SELECT 'procedures.encounter_id -> encounters',
           COUNT(*),
           COUNT(*) FILTER (WHERE pc.encounter_id IS NULL),
           COUNT(*) FILTER (WHERE pc.encounter_id IS NOT NULL AND e.encounter_id IS NULL)
    FROM procedures pc
    LEFT JOIN encounters e ON e.encounter_id = pc.encounter_id
    UNION ALL
    SELECT 'procedures.provider_id -> providers',
           COUNT(*),
           COUNT(*) FILTER (WHERE pc.provider_id IS NULL),
           COUNT(*) FILTER (WHERE pc.provider_id IS NOT NULL AND pr.provider_id IS NULL)
    FROM procedures pc
    LEFT JOIN providers pr ON pr.provider_id = pc.provider_id
    UNION ALL
    SELECT 'billing.encounter_id -> encounters',
           COUNT(*),
           COUNT(*) FILTER (WHERE b.encounter_id IS NULL),
           COUNT(*) FILTER (WHERE b.encounter_id IS NOT NULL AND e.encounter_id IS NULL)
    FROM billing b
    LEFT JOIN encounters e ON e.encounter_id = b.encounter_id
)
SELECT relationship,
       total_rows,
       null_fk_rows,
       ROUND(100.0 * null_fk_rows / NULLIF(total_rows, 0), 3) AS null_pct,
       orphan_rows,
       ROUND(100.0 * orphan_rows / NULLIF(total_rows, 0), 3) AS orphan_pct
FROM checks
ORDER BY orphan_rows DESC, null_fk_rows DESC, relationship;

-- === B. Duplicates / "looks unique but is not" ==========================================
SELECT 'B1. Duplicate patients' AS section;

WITH exact_person AS (
    SELECT LOWER(BTRIM(first_name)) AS fn,
           LOWER(BTRIM(last_name)) AS ln,
           date_of_birth,
           LOWER(BTRIM(sex)) AS sx,
           COUNT(*) AS cnt
    FROM patients
    GROUP BY 1, 2, 3, 4
    HAVING COUNT(*) > 1
),
no_sex_person AS (
    SELECT LOWER(BTRIM(first_name)) AS fn,
           LOWER(BTRIM(last_name)) AS ln,
           date_of_birth,
           COUNT(*) AS cnt
    FROM patients
    GROUP BY 1, 2, 3
    HAVING COUNT(*) > 1
)
SELECT (SELECT COUNT(*) FROM patients) AS total_patients,
       (SELECT COUNT(*) FROM exact_person) AS dup_groups_name_dob_sex,
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM exact_person) AS extra_rows_name_dob_sex,
       (SELECT COUNT(*) FROM no_sex_person) AS dup_groups_name_dob,
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM no_sex_person) AS extra_rows_name_dob;

SELECT 'B2. Duplicate providers / NPI checks' AS section;

SELECT COUNT(*) AS total_providers,
       COUNT(*) FILTER (WHERE npi IS NULL OR BTRIM(npi) = '') AS null_or_blank_npi,
       COUNT(DISTINCT npi) FILTER (WHERE npi IS NOT NULL AND BTRIM(npi) <> '') AS distinct_nonblank_npi,
       COUNT(*) - COUNT(DISTINCT npi) FILTER (WHERE npi IS NOT NULL AND BTRIM(npi) <> '') AS nonunique_or_missing_npi_rows
FROM providers;

SELECT npi, COUNT(*) AS provider_rows, STRING_AGG(provider_id::text || ':' || full_name, ' | ' ORDER BY provider_id) AS examples
FROM providers
WHERE npi IS NOT NULL AND BTRIM(npi) <> ''
GROUP BY npi
HAVING COUNT(*) > 1
ORDER BY provider_rows DESC, npi
LIMIT 20;

SELECT 'B3. Duplicate encounters / diagnoses / procedures / billing' AS section;

WITH dup_enc AS (
    SELECT patient_id, provider_id, admission_date, COUNT(*) AS cnt
    FROM encounters
    GROUP BY 1, 2, 3
    HAVING COUNT(*) > 1
),
same_day_pat AS (
    SELECT patient_id, admission_date, COUNT(*) AS cnt
    FROM encounters
    GROUP BY 1, 2
    HAVING COUNT(*) > 1
),
dup_dx_raw AS (
    SELECT encounter_id, icd10_code, COUNT(*) AS cnt
    FROM diagnoses
    GROUP BY 1, 2
    HAVING COUNT(*) > 1
),
dup_dx_norm AS (
    SELECT encounter_id, UPPER(REPLACE(BTRIM(icd10_code), '.', '')) AS norm_code, COUNT(*) AS cnt
    FROM diagnoses
    GROUP BY 1, 2
    HAVING COUNT(*) > 1
),
dup_proc AS (
    SELECT encounter_id, cpt_code, performed_at, COUNT(*) AS cnt
    FROM procedures
    GROUP BY 1, 2, 3
    HAVING COUNT(*) > 1
),
dup_bill_exact AS (
    SELECT encounter_id, charge_amount, payer_type, billed_at, paid_amount, payment_status, COUNT(*) AS cnt
    FROM billing
    GROUP BY 1, 2, 3, 4, 5, 6
    HAVING COUNT(*) > 1
)
SELECT 'encounters (patient, provider, admission_date)' AS check_name,
       (SELECT COUNT(*) FROM encounters) AS total_rows,
       (SELECT COUNT(*) FROM dup_enc) AS dup_groups,
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM dup_enc) AS extra_rows
UNION ALL
SELECT 'encounters same patient + same admission_date',
       (SELECT COUNT(*) FROM encounters),
       (SELECT COUNT(*) FROM same_day_pat),
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM same_day_pat)
UNION ALL
SELECT 'diagnoses (encounter_id, raw icd10_code)',
       (SELECT COUNT(*) FROM diagnoses),
       (SELECT COUNT(*) FROM dup_dx_raw),
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM dup_dx_raw)
UNION ALL
SELECT 'diagnoses (encounter_id, normalised icd10_code)',
       (SELECT COUNT(*) FROM diagnoses),
       (SELECT COUNT(*) FROM dup_dx_norm),
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM dup_dx_norm)
UNION ALL
SELECT 'procedures (encounter_id, cpt_code, performed_at)',
       (SELECT COUNT(*) FROM procedures),
       (SELECT COUNT(*) FROM dup_proc),
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM dup_proc)
UNION ALL
SELECT 'billing exact duplicate rows (excluding billing_id)',
       (SELECT COUNT(*) FROM billing),
       (SELECT COUNT(*) FROM dup_bill_exact),
       (SELECT COALESCE(SUM(cnt - 1), 0) FROM dup_bill_exact);

WITH dx_primary_per_enc AS (
    SELECT encounter_id,
           COUNT(*) FILTER (WHERE is_primary IS TRUE) AS primary_cnt
    FROM diagnoses
    GROUP BY encounter_id
)
SELECT CASE
           WHEN primary_cnt = 0 THEN '0 primary diagnoses'
           WHEN primary_cnt = 1 THEN '1 primary diagnosis'
           ELSE '2+ primary diagnoses'
       END AS primary_dx_bucket,
       COUNT(*) AS encounter_count
FROM dx_primary_per_enc
GROUP BY 1
ORDER BY 1;

-- === C. NULLs and the system upgrade ====================================================
SELECT 'C1. encounters.department_id upgrade boundary' AS section;

SELECT MIN(admission_date) FILTER (WHERE department_id IS NULL) AS min_adm_null_dept,
       MAX(admission_date) FILTER (WHERE department_id IS NULL) AS max_adm_null_dept,
       MIN(admission_date) FILTER (WHERE department_id IS NOT NULL) AS min_adm_with_dept,
       MAX(admission_date) FILTER (WHERE department_id IS NOT NULL) AS max_adm_with_dept,
       COUNT(*) FILTER (WHERE department_id IS NULL) AS null_dept_rows,
       COUNT(*) FILTER (WHERE department_id IS NOT NULL) AS nonnull_dept_rows
FROM encounters;

SELECT DATE_TRUNC('month', admission_date)::date AS adm_month,
       COUNT(*) AS encounters,
       COUNT(department_id) AS with_dept_id,
       COUNT(*) FILTER (WHERE department_id IS NULL) AS null_dept_id,
       ROUND(100.0 * COUNT(department_id) / COUNT(*), 2) AS pct_populated
FROM encounters
GROUP BY 1
ORDER BY 1;

SELECT 'C2. encounters.discharge_date NULLs by visit_type and age' AS section;

SELECT visit_type,
       COUNT(*) AS total_rows,
       COUNT(*) FILTER (WHERE discharge_date IS NULL) AS null_discharge,
       ROUND(100.0 * COUNT(*) FILTER (WHERE discharge_date IS NULL) / COUNT(*), 2) AS null_discharge_pct,
       MIN(admission_date) FILTER (WHERE discharge_date IS NULL) AS earliest_open_adm,
       MAX(admission_date) FILTER (WHERE discharge_date IS NULL) AS latest_open_adm
FROM encounters
GROUP BY visit_type
ORDER BY total_rows DESC;

SELECT 'C3. Non-PK NULL / blank counts across all tables' AS section;

SELECT 'specialties.specialty_name' AS col, COUNT(*) AS total, COUNT(*) FILTER (WHERE specialty_name IS NULL OR BTRIM(specialty_name) = '') AS null_or_blank FROM specialties
UNION ALL SELECT 'departments.department_name', COUNT(*), COUNT(*) FILTER (WHERE department_name IS NULL OR BTRIM(department_name) = '') FROM departments
UNION ALL SELECT 'departments.hospital_id', COUNT(*), COUNT(*) FILTER (WHERE hospital_id IS NULL) FROM departments
UNION ALL SELECT 'departments.hospital_name', COUNT(*), COUNT(*) FILTER (WHERE hospital_name IS NULL OR BTRIM(hospital_name) = '') FROM departments
UNION ALL SELECT 'providers.full_name', COUNT(*), COUNT(*) FILTER (WHERE full_name IS NULL OR BTRIM(full_name) = '') FROM providers
UNION ALL SELECT 'providers.npi', COUNT(*), COUNT(*) FILTER (WHERE npi IS NULL OR BTRIM(npi) = '') FROM providers
UNION ALL SELECT 'providers.active', COUNT(*), COUNT(*) FILTER (WHERE active IS NULL) FROM providers
UNION ALL SELECT 'providers.hired_at', COUNT(*), COUNT(*) FILTER (WHERE hired_at IS NULL) FROM providers
UNION ALL SELECT 'patients.first_name', COUNT(*), COUNT(*) FILTER (WHERE first_name IS NULL OR BTRIM(first_name) = '') FROM patients
UNION ALL SELECT 'patients.last_name', COUNT(*), COUNT(*) FILTER (WHERE last_name IS NULL OR BTRIM(last_name) = '') FROM patients
UNION ALL SELECT 'patients.date_of_birth', COUNT(*), COUNT(*) FILTER (WHERE date_of_birth IS NULL) FROM patients
UNION ALL SELECT 'patients.sex', COUNT(*), COUNT(*) FILTER (WHERE sex IS NULL OR BTRIM(sex) = '') FROM patients
UNION ALL SELECT 'patients.city', COUNT(*), COUNT(*) FILTER (WHERE city IS NULL OR BTRIM(city) = '') FROM patients
UNION ALL SELECT 'patients.region', COUNT(*), COUNT(*) FILTER (WHERE region IS NULL OR BTRIM(region) = '') FROM patients
UNION ALL SELECT 'patients.registered_at', COUNT(*), COUNT(*) FILTER (WHERE registered_at IS NULL) FROM patients
UNION ALL SELECT 'encounters.visit_type', COUNT(*), COUNT(*) FILTER (WHERE visit_type IS NULL OR BTRIM(visit_type) = '') FROM encounters
UNION ALL SELECT 'encounters.admission_date', COUNT(*), COUNT(*) FILTER (WHERE admission_date IS NULL) FROM encounters
UNION ALL SELECT 'encounters.discharge_date', COUNT(*), COUNT(*) FILTER (WHERE discharge_date IS NULL) FROM encounters
UNION ALL SELECT 'encounters.admission_source', COUNT(*), COUNT(*) FILTER (WHERE admission_source IS NULL OR BTRIM(admission_source) = '') FROM encounters
UNION ALL SELECT 'encounters.discharge_disposition', COUNT(*), COUNT(*) FILTER (WHERE discharge_disposition IS NULL OR BTRIM(discharge_disposition) = '') FROM encounters
UNION ALL SELECT 'diagnoses.icd10_code', COUNT(*), COUNT(*) FILTER (WHERE icd10_code IS NULL OR BTRIM(icd10_code) = '') FROM diagnoses
UNION ALL SELECT 'diagnoses.icd10_description', COUNT(*), COUNT(*) FILTER (WHERE icd10_description IS NULL OR BTRIM(icd10_description) = '') FROM diagnoses
UNION ALL SELECT 'diagnoses.is_primary', COUNT(*), COUNT(*) FILTER (WHERE is_primary IS NULL) FROM diagnoses
UNION ALL SELECT 'diagnoses.diagnosed_at', COUNT(*), COUNT(*) FILTER (WHERE diagnosed_at IS NULL) FROM diagnoses
UNION ALL SELECT 'procedures.cpt_code', COUNT(*), COUNT(*) FILTER (WHERE cpt_code IS NULL OR BTRIM(cpt_code) = '') FROM procedures
UNION ALL SELECT 'procedures.cpt_description', COUNT(*), COUNT(*) FILTER (WHERE cpt_description IS NULL OR BTRIM(cpt_description) = '') FROM procedures
UNION ALL SELECT 'procedures.performed_at', COUNT(*), COUNT(*) FILTER (WHERE performed_at IS NULL) FROM procedures
UNION ALL SELECT 'billing.charge_amount', COUNT(*), COUNT(*) FILTER (WHERE charge_amount IS NULL) FROM billing
UNION ALL SELECT 'billing.payer_type', COUNT(*), COUNT(*) FILTER (WHERE payer_type IS NULL OR BTRIM(payer_type) = '') FROM billing
UNION ALL SELECT 'billing.billed_at', COUNT(*), COUNT(*) FILTER (WHERE billed_at IS NULL) FROM billing
UNION ALL SELECT 'billing.paid_amount', COUNT(*), COUNT(*) FILTER (WHERE paid_amount IS NULL) FROM billing
UNION ALL SELECT 'billing.payment_status', COUNT(*), COUNT(*) FILTER (WHERE payment_status IS NULL OR BTRIM(payment_status) = '') FROM billing
ORDER BY null_or_blank DESC, col;

-- === D. Free text / coding drift ========================================================
SELECT 'D1. Categorical text value distributions' AS section;

SELECT 'patients.sex' AS column_name, COALESCE(QUOTE_LITERAL(sex), '<NULL>') AS raw_value, COUNT(*) AS row_count FROM patients GROUP BY sex
UNION ALL SELECT 'encounters.visit_type', COALESCE(QUOTE_LITERAL(visit_type), '<NULL>'), COUNT(*) FROM encounters GROUP BY visit_type
UNION ALL SELECT 'encounters.admission_source', COALESCE(QUOTE_LITERAL(admission_source), '<NULL>'), COUNT(*) FROM encounters GROUP BY admission_source
UNION ALL SELECT 'encounters.discharge_disposition', COALESCE(QUOTE_LITERAL(discharge_disposition), '<NULL>'), COUNT(*) FROM encounters GROUP BY discharge_disposition
UNION ALL SELECT 'billing.payer_type', COALESCE(QUOTE_LITERAL(payer_type), '<NULL>'), COUNT(*) FROM billing GROUP BY payer_type
UNION ALL SELECT 'billing.payment_status', COALESCE(QUOTE_LITERAL(payment_status), '<NULL>'), COUNT(*) FROM billing GROUP BY payment_status
ORDER BY column_name, row_count DESC;

SELECT 'D2. departments.hospital_id -> hospital_name consistency' AS section;

SELECT hospital_id, COUNT(DISTINCT hospital_name) AS distinct_names, STRING_AGG(DISTINCT hospital_name, ' | ') AS names
FROM departments
GROUP BY hospital_id
HAVING COUNT(DISTINCT hospital_name) > 1;

SELECT 'D3. diagnoses.icd10_code coding drift' AS section;

SELECT COUNT(*) AS total_dx_rows,
       COUNT(DISTINCT icd10_code) AS raw_distinct_codes,
       COUNT(DISTINCT UPPER(REPLACE(BTRIM(icd10_code), '.', ''))) AS normalised_distinct_codes,
       COUNT(*) FILTER (WHERE icd10_code <> BTRIM(icd10_code)) AS leading_trailing_spaces,
       COUNT(*) FILTER (WHERE icd10_code <> UPPER(icd10_code)) AS lowercase_chars,
       COUNT(*) FILTER (WHERE icd10_code LIKE '%.%') AS with_dot,
       COUNT(*) FILTER (WHERE icd10_code NOT LIKE '%.%') AS without_dot,
       COUNT(*) FILTER (WHERE UPPER(BTRIM(icd10_code)) !~ '^[A-Z][0-9]{2}(\.?[A-Z0-9]{1,4})?$') AS non_icd10_shape
FROM diagnoses;

SELECT UPPER(REPLACE(BTRIM(icd10_code), '.', '')) AS norm_code,
       COUNT(DISTINCT icd10_code) AS raw_code_variants,
       COUNT(DISTINCT icd10_description) AS distinct_descriptions,
       COUNT(*) AS row_count,
       STRING_AGG(DISTINCT icd10_code, ' | ') AS sample_raw_codes
FROM diagnoses
GROUP BY 1
HAVING COUNT(DISTINCT icd10_code) > 1 OR COUNT(DISTINCT icd10_description) > 1
ORDER BY row_count DESC
LIMIT 20;

SELECT 'D4. procedures.cpt_code coding drift' AS section;

SELECT COUNT(*) AS total_proc_rows,
       COUNT(DISTINCT cpt_code) AS raw_distinct_codes,
       COUNT(DISTINCT UPPER(BTRIM(cpt_code))) AS normalised_distinct_codes,
       COUNT(*) FILTER (WHERE cpt_code <> BTRIM(cpt_code)) AS leading_trailing_spaces,
       COUNT(*) FILTER (WHERE cpt_code <> UPPER(cpt_code)) AS lowercase_chars,
       COUNT(*) FILTER (WHERE BTRIM(cpt_code) !~ '^[0-9]{5}$') AS not_5_digits,
       COUNT(*) FILTER (WHERE UPPER(BTRIM(cpt_code)) !~ '^([0-9]{5}|[A-Z][0-9]{4})$') AS not_cpt_or_hcpcs
FROM procedures;

SELECT UPPER(BTRIM(cpt_code)) AS norm_code,
       COUNT(DISTINCT cpt_code) AS raw_code_variants,
       COUNT(DISTINCT cpt_description) AS distinct_descriptions,
       COUNT(*) AS row_count
FROM procedures
GROUP BY 1
HAVING COUNT(DISTINCT cpt_code) > 1 OR COUNT(DISTINCT cpt_description) > 1
ORDER BY row_count DESC
LIMIT 20;

-- === E. Dates ===========================================================================
SELECT 'E1. Date ranges and anomalies' AS section;

SELECT MIN(admission_date) AS min_adm,
       MAX(admission_date) AS max_adm,
       MIN(discharge_date) AS min_disch,
       MAX(discharge_date) AS max_disch
FROM encounters;

SELECT 'encounters: discharge_date < admission_date' AS check_name,
       COUNT(*) AS bad_rows,
       (SELECT COUNT(*) FROM encounters) AS denominator
FROM encounters
WHERE discharge_date < admission_date
UNION ALL
SELECT 'encounters: admission_date > CURRENT_DATE',
       COUNT(*),
       (SELECT COUNT(*) FROM encounters)
FROM encounters
WHERE admission_date > CURRENT_DATE
UNION ALL
SELECT 'encounters: discharge_date > CURRENT_DATE',
       COUNT(*),
       (SELECT COUNT(*) FROM encounters)
FROM encounters
WHERE discharge_date > CURRENT_DATE
UNION ALL
SELECT 'encounters: admission_date < patient.date_of_birth',
       COUNT(*),
       (SELECT COUNT(*) FROM encounters e JOIN patients p ON p.patient_id = e.patient_id)
FROM encounters e
JOIN patients p ON p.patient_id = e.patient_id
WHERE e.admission_date < p.date_of_birth
UNION ALL
SELECT 'encounters: admission_date < patient.registered_at',
       COUNT(*),
       (SELECT COUNT(*) FROM encounters e JOIN patients p ON p.patient_id = e.patient_id)
FROM encounters e
JOIN patients p ON p.patient_id = e.patient_id
WHERE e.admission_date < p.registered_at
UNION ALL
SELECT 'encounters: admission_date < provider.hired_at',
       COUNT(*),
       (SELECT COUNT(*) FROM encounters e JOIN providers pr ON pr.provider_id = e.provider_id)
FROM encounters e
JOIN providers pr ON pr.provider_id = e.provider_id
WHERE e.admission_date < pr.hired_at
UNION ALL
SELECT 'diagnoses: diagnosed_at < admission_date or > discharge_date',
       COUNT(*),
       (SELECT COUNT(*) FROM diagnoses d JOIN encounters e ON e.encounter_id = d.encounter_id)
FROM diagnoses d
JOIN encounters e ON e.encounter_id = d.encounter_id
WHERE d.diagnosed_at < e.admission_date
   OR (e.discharge_date IS NOT NULL AND d.diagnosed_at > e.discharge_date)
UNION ALL
SELECT 'procedures: performed_at < admission_date or > discharge_date',
       COUNT(*),
       (SELECT COUNT(*) FROM procedures pc JOIN encounters e ON e.encounter_id = pc.encounter_id)
FROM procedures pc
JOIN encounters e ON e.encounter_id = pc.encounter_id
WHERE pc.performed_at < e.admission_date
   OR (e.discharge_date IS NOT NULL AND pc.performed_at > e.discharge_date)
UNION ALL
SELECT 'billing: billed_at < admission_date',
       COUNT(*),
       (SELECT COUNT(*) FROM billing b JOIN encounters e ON e.encounter_id = b.encounter_id)
FROM billing b
JOIN encounters e ON e.encounter_id = b.encounter_id
WHERE b.billed_at < e.admission_date;

SELECT EXTRACT(YEAR FROM admission_date)::int AS adm_year,
       COUNT(*) AS encounter_count
FROM encounters
GROUP BY 1
ORDER BY 1;

-- === F. Denormalised copy: encounters.specialty_id ======================================
SELECT 'F. encounters.specialty_id vs providers.specialty_id' AS section;

SELECT COUNT(*) AS joined_encounters,
       COUNT(*) FILTER (WHERE e.specialty_id = pr.specialty_id) AS matching_specialty,
       COUNT(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM pr.specialty_id) AS mismatch_specialty,
       ROUND(100.0 * COUNT(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM pr.specialty_id) / COUNT(*), 2) AS mismatch_pct
FROM encounters e
JOIN providers pr ON pr.provider_id = e.provider_id;

SELECT LOWER(BTRIM(e.visit_type)) AS visit_type_norm,
       COUNT(*) AS encounters,
       COUNT(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM pr.specialty_id) AS mismatches,
       ROUND(100.0 * COUNT(*) FILTER (WHERE e.specialty_id IS DISTINCT FROM pr.specialty_id) / COUNT(*), 2) AS mismatch_pct
FROM encounters e
JOIN providers pr ON pr.provider_id = e.provider_id
GROUP BY 1
ORDER BY encounters DESC;

-- === G. Money ===========================================================================
SELECT 'G1. Billing amounts and anomalies' AS section;

SELECT COUNT(*) AS total_billing_rows,
       COUNT(*) FILTER (WHERE charge_amount IS NULL) AS null_charge,
       COUNT(*) FILTER (WHERE charge_amount < 0) AS neg_charge,
       COUNT(*) FILTER (WHERE charge_amount = 0) AS zero_charge,
       COUNT(*) FILTER (WHERE paid_amount IS NULL) AS null_paid,
       COUNT(*) FILTER (WHERE paid_amount < 0) AS neg_paid,
       COUNT(*) FILTER (WHERE paid_amount = 0) AS zero_paid,
       COUNT(*) FILTER (WHERE paid_amount > charge_amount) AS paid_gt_charge,
       ROUND(SUM(charge_amount), 2) AS total_charged,
       ROUND(SUM(paid_amount), 2) AS total_paid
FROM billing;

SELECT COALESCE(payment_status, '<NULL>') AS payment_status,
       COUNT(*) AS rows,
       COUNT(*) FILTER (WHERE charge_amount <= 0) AS nonpos_charge,
       COUNT(*) FILTER (WHERE paid_amount = 0) AS zero_paid,
       COUNT(*) FILTER (WHERE paid_amount > 0 AND paid_amount < charge_amount) AS partial_paid,
       COUNT(*) FILTER (WHERE paid_amount = charge_amount) AS full_paid,
       COUNT(*) FILTER (WHERE paid_amount > charge_amount) AS over_paid,
       ROUND(SUM(charge_amount), 2) AS sum_charged,
       ROUND(SUM(paid_amount), 2) AS sum_paid
FROM billing
GROUP BY 1
ORDER BY rows DESC;

SELECT 'G2. Billing rows per encounter distribution & orphan billing dollars' AS section;

WITH per_enc AS (
    SELECT encounter_id, COUNT(*) AS bill_cnt
    FROM billing
    GROUP BY encounter_id
)
SELECT bill_cnt AS bills_per_encounter,
       COUNT(*) AS encounter_ids
FROM per_enc
GROUP BY bill_cnt
ORDER BY bill_cnt;

SELECT COUNT(*) AS orphan_billing_rows,
       ROUND(COALESCE(SUM(b.charge_amount), 0), 2) AS orphan_charge_amount,
       ROUND(COALESCE(SUM(b.paid_amount), 0), 2) AS orphan_paid_amount
FROM billing b
LEFT JOIN encounters e ON e.encounter_id = b.encounter_id
WHERE e.encounter_id IS NULL;

-- === H. Provider department history (feeds Constraint 4) =================================
SELECT 'H. Provider department history summary' AS section;

WITH post_upgrade AS (
    SELECT e.provider_id,
           e.department_id,
           MIN(e.admission_date) AS first_seen,
           MAX(e.admission_date) AS last_seen,
           COUNT(*) AS enc_cnt
    FROM encounters e
    JOIN providers p ON p.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
    GROUP BY e.provider_id, e.department_id
),
prov_dept_cnt AS (
    SELECT provider_id,
           COUNT(*) AS distinct_post_upgrade_depts,
           SUM(enc_cnt) AS post_upgrade_encounters
    FROM post_upgrade
    GROUP BY provider_id
)
SELECT (SELECT COUNT(*) FROM providers) AS total_providers,
       (SELECT COUNT(*) FROM prov_dept_cnt) AS valid_providers_with_post_upgrade_enc,
       (SELECT COUNT(*) FROM prov_dept_cnt WHERE distinct_post_upgrade_depts > 1) AS providers_seen_in_multi_depts,
       (SELECT COUNT(*)
        FROM providers p
        LEFT JOIN prov_dept_cnt pd ON pd.provider_id = p.provider_id
        WHERE pd.provider_id IS NULL) AS providers_without_post_upgrade_enc,
       (SELECT COUNT(DISTINCT e.provider_id)
        FROM encounters e
        LEFT JOIN providers p ON p.provider_id = e.provider_id
        WHERE e.department_id IS NOT NULL AND p.provider_id IS NULL) AS orphan_provider_ids_post_upgrade;

SELECT COUNT(*) AS post_upgrade_encounters_with_valid_provider,
       COUNT(*) FILTER (WHERE e.department_id <> pr.department_id) AS encounters_diff_from_provider_current_dept,
       ROUND(100.0 * COUNT(*) FILTER (WHERE e.department_id <> pr.department_id) / COUNT(*), 2) AS pct_diff
FROM encounters e
JOIN providers pr ON pr.provider_id = e.provider_id
WHERE e.department_id IS NOT NULL;
