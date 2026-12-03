-- LOAD 24: fact_encounter and fact_billing inside ONE consistent transaction (Read Committed;
-- serialized across runs by the advisory lock in 90_refresh_all.sql).
-- Must run AFTER dimensions (20, 21, 22) and BEFORE bridges (23) because bridges FK to fact_encounter.
--
-- Optional psql variables: -v window_start='YYYY-MM-DD' -v window_end='YYYY-MM-DD'
-- When omitted, defaults to the full date range in reporting_staging.stg_encounters / stg_billing.

\if :{?window_start}
\else
\set window_start '1900-01-01'
\endif
\if :{?window_end}
\else
\set window_end '9999-12-31'
\endif

BEGIN;

-- 1. Load / upsert fact_encounter with as-of SCD Type 2 dim_provider lookup and 30-day readmission flags.
WITH max_extract AS (
    SELECT MAX(COALESCE(discharge_date, admission_date)) AS max_extract_date
    FROM reporting_staging.stg_encounters
    WHERE NOT has_invalid_dates
),
ordered_enc AS (
    SELECT e.*,
           LEAD(e.admission_date) OVER (
               PARTITION BY e.patient_id
               ORDER BY e.admission_date, e.encounter_id
           ) AS next_admission_date
    FROM reporting_staging.stg_encounters e
),
enriched AS (
    SELECT o.encounter_id,
           COALESCE(dd_adm.date_key, -1) AS admission_date_key,
           CASE
               WHEN o.is_open_encounter OR o.has_invalid_dates THEN -1
               ELSE COALESCE(dd_dis.date_key, -1)
           END AS discharge_date_key,
           COALESCE(dp.patient_sk, -1) AS patient_sk,
           -- As-of lookup on encounter admission_date (never current unless valid on that date).
           COALESCE(dpr.provider_sk, -1) AS provider_sk,
           COALESCE(ddept.department_sk, -1) AS department_sk,
           COALESCE(dspec.specialty_sk, -1) AS specialty_sk,
           COALESCE(dvt.visit_type_sk, -1) AS visit_type_sk,
           o.admission_date,
           o.discharge_date,
           o.admission_source,
           o.discharge_disposition,
           o.is_open_encounter,
           o.has_invalid_dates,
           (
               o.visit_type_code = 'inpatient'
               AND NOT o.is_open_encounter
               AND NOT o.has_invalid_dates
               AND o.discharge_disposition NOT IN ('expired', 'planned_readmission', 'transferred')
               AND o.discharge_date <= mx.max_extract_date - 30
           ) AS is_eligible_readm_index,
           (
               o.visit_type_code = 'inpatient'
               AND NOT o.is_open_encounter
               AND NOT o.has_invalid_dates
               AND o.discharge_disposition NOT IN ('expired', 'planned_readmission', 'transferred')
               AND o.discharge_date <= mx.max_extract_date - 30
               AND o.next_admission_date IS NOT NULL
               AND o.next_admission_date >= o.discharge_date
               AND o.next_admission_date <= o.discharge_date + 30
           ) AS is_readmitted_30d,
           CASE
               WHEN o.discharge_date IS NOT NULL AND NOT o.has_invalid_dates AND o.next_admission_date IS NOT NULL
               THEN (o.next_admission_date - o.discharge_date)
               ELSE NULL
           END AS days_to_next_encounter,
           CASE
               WHEN o.discharge_date IS NOT NULL AND NOT o.has_invalid_dates
               THEN (o.discharge_date - o.admission_date)
               ELSE NULL
           END AS length_of_stay_days,
           CASE
               WHEN dpr.provider_sk IS NOT NULL AND dpr.provider_id > 0
               THEN (o.specialty_id IS NOT DISTINCT FROM dpr.specialty_id)
               ELSE NULL
           END AS specialty_matches_provider
    FROM ordered_enc o
    CROSS JOIN max_extract mx
    LEFT JOIN reporting.dim_date dd_adm       ON dd_adm.full_date = o.admission_date
    LEFT JOIN reporting.dim_date dd_dis       ON dd_dis.full_date = o.discharge_date
    LEFT JOIN reporting.dim_patient dp        ON dp.patient_id = o.patient_id
    LEFT JOIN reporting.dim_provider dpr      ON dpr.provider_id = o.provider_id
                                             AND o.admission_date BETWEEN dpr.valid_from AND dpr.valid_to
    LEFT JOIN reporting.dim_department ddept  ON ddept.department_id = o.department_id
    LEFT JOIN reporting.dim_specialty dspec   ON dspec.specialty_id = o.specialty_id
    LEFT JOIN reporting.dim_visit_type dvt    ON dvt.visit_type_code = o.visit_type_code
    WHERE o.admission_date BETWEEN DATE :'window_start' AND DATE :'window_end'
)
INSERT INTO reporting.fact_encounter (
    encounter_id, admission_date_key, discharge_date_key,
    patient_sk, provider_sk, department_sk, specialty_sk, visit_type_sk,
    admission_date, discharge_date, admission_source, discharge_disposition,
    is_open_encounter, has_invalid_dates, is_eligible_readm_index, is_readmitted_30d,
    days_to_next_encounter, length_of_stay_days, specialty_matches_provider
)
SELECT encounter_id, admission_date_key, discharge_date_key,
       patient_sk, provider_sk, department_sk, specialty_sk, visit_type_sk,
       admission_date, discharge_date, admission_source, discharge_disposition,
       is_open_encounter, has_invalid_dates, is_eligible_readm_index, is_readmitted_30d,
       days_to_next_encounter, length_of_stay_days, specialty_matches_provider
FROM enriched
ON CONFLICT (encounter_id) DO UPDATE
SET admission_date_key         = EXCLUDED.admission_date_key,
    discharge_date_key         = EXCLUDED.discharge_date_key,
    patient_sk                 = EXCLUDED.patient_sk,
    provider_sk                = EXCLUDED.provider_sk,
    department_sk              = EXCLUDED.department_sk,
    specialty_sk               = EXCLUDED.specialty_sk,
    visit_type_sk              = EXCLUDED.visit_type_sk,
    admission_date             = EXCLUDED.admission_date,
    discharge_date             = EXCLUDED.discharge_date,
    admission_source           = EXCLUDED.admission_source,
    discharge_disposition      = EXCLUDED.discharge_disposition,
    is_open_encounter          = EXCLUDED.is_open_encounter,
    has_invalid_dates          = EXCLUDED.has_invalid_dates,
    is_eligible_readm_index    = EXCLUDED.is_eligible_readm_index,
    is_readmitted_30d          = EXCLUDED.is_readmitted_30d,
    days_to_next_encounter     = EXCLUDED.days_to_next_encounter,
    length_of_stay_days        = EXCLUDED.length_of_stay_days,
    specialty_matches_provider = EXCLUDED.specialty_matches_provider
WHERE reporting.fact_encounter.admission_date_key IS DISTINCT FROM EXCLUDED.admission_date_key
   OR reporting.fact_encounter.discharge_date_key IS DISTINCT FROM EXCLUDED.discharge_date_key
   OR reporting.fact_encounter.patient_sk IS DISTINCT FROM EXCLUDED.patient_sk
   OR reporting.fact_encounter.provider_sk IS DISTINCT FROM EXCLUDED.provider_sk
   OR reporting.fact_encounter.department_sk IS DISTINCT FROM EXCLUDED.department_sk
   OR reporting.fact_encounter.specialty_sk IS DISTINCT FROM EXCLUDED.specialty_sk
   OR reporting.fact_encounter.visit_type_sk IS DISTINCT FROM EXCLUDED.visit_type_sk
   OR reporting.fact_encounter.discharge_date IS DISTINCT FROM EXCLUDED.discharge_date
   OR reporting.fact_encounter.is_eligible_readm_index IS DISTINCT FROM EXCLUDED.is_eligible_readm_index
   OR reporting.fact_encounter.is_readmitted_30d IS DISTINCT FROM EXCLUDED.is_readmitted_30d
   OR reporting.fact_encounter.days_to_next_encounter IS DISTINCT FROM EXCLUDED.days_to_next_encounter;

-- 2. Load / upsert fact_billing at billing-line grain (separate from encounter grain; preserves orphans).
INSERT INTO reporting.fact_billing (
    billing_id, encounter_id, encounter_sk, billed_date_key, specialty_sk,
    payer_type, payment_status_raw, is_orphan_encounter, is_exact_duplicate_suspect,
    charge_amount, paid_amount
)
SELECT b.billing_id,
       b.encounter_id,
       fe.encounter_sk,
       COALESCE(dd_bill.date_key, -1) AS billed_date_key,
       COALESCE(fe.specialty_sk, -1) AS specialty_sk,
       b.payer_type,
       b.payment_status_raw,
       b.is_orphan_encounter,
       b.is_exact_duplicate_suspect,
       b.charge_amount,
       b.paid_amount
FROM reporting_staging.stg_billing b
LEFT JOIN reporting.fact_encounter fe ON fe.encounter_id = b.encounter_id
LEFT JOIN reporting.dim_date dd_bill  ON dd_bill.full_date = COALESCE(fe.admission_date, b.billed_at)
WHERE COALESCE(fe.admission_date, b.billed_at) BETWEEN DATE :'window_start' AND DATE :'window_end'
ON CONFLICT (billing_id) DO UPDATE
SET encounter_sk               = EXCLUDED.encounter_sk,
    billed_date_key            = EXCLUDED.billed_date_key,
    specialty_sk               = EXCLUDED.specialty_sk,
    payer_type                 = EXCLUDED.payer_type,
    payment_status_raw         = EXCLUDED.payment_status_raw,
    is_orphan_encounter        = EXCLUDED.is_orphan_encounter,
    is_exact_duplicate_suspect = EXCLUDED.is_exact_duplicate_suspect,
    charge_amount              = EXCLUDED.charge_amount,
    paid_amount                = EXCLUDED.paid_amount
WHERE reporting.fact_billing.encounter_sk IS DISTINCT FROM EXCLUDED.encounter_sk
   OR reporting.fact_billing.billed_date_key IS DISTINCT FROM EXCLUDED.billed_date_key
   OR reporting.fact_billing.specialty_sk IS DISTINCT FROM EXCLUDED.specialty_sk
   OR reporting.fact_billing.charge_amount IS DISTINCT FROM EXCLUDED.charge_amount
   OR reporting.fact_billing.paid_amount IS DISTINCT FROM EXCLUDED.paid_amount;

COMMIT;

ANALYZE reporting.dim_date;
ANALYZE reporting.dim_provider;
ANALYZE reporting.dim_patient;
ANALYZE reporting.dim_specialty;
ANALYZE reporting.dim_department;
ANALYZE reporting.dim_visit_type;
ANALYZE reporting.fact_encounter;
ANALYZE reporting.fact_billing;
