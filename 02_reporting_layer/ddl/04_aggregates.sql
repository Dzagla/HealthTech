-- 04: Pre-computed aggregates (materialised views).
-- Measure-first rule (ADR-003):
--   * Q3 measured at 8.083 ms via partial index ix_fact_enc_readm_eligible (Index Only Scan, Heap Fetches: 0)
--     -> NO aggregate needed for Q3.
--   * Q2 measured at 917.973 ms (13 MB + 11 MB disk sort across two bridges) -> agg_dx_proc_pair_counts (1.109 ms).
--   * Q1 (257.105 ms, 5976 kB disk sort) and Q4 (306.505 ms, 6248 kB disk sort) still spilled to disk
--     against the indexed fact tables because PostgreSQL must sort to evaluate COUNT(DISTINCT ...).
--   -> Adding agg_encounters_month_specialty_visit and agg_revenue_month_specialty at exact reported grain.

CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.agg_encounters_month_specialty_visit AS
SELECT dd.month_start_date AS adm_month,
       ds.specialty_sk,
       ds.specialty_name,
       dvt.visit_type_sk,
       dvt.visit_type_code AS visit_type,
       COUNT(*) AS encounter_count,
       COUNT(DISTINCT fe.patient_sk) AS distinct_patients
FROM reporting.fact_encounter fe
JOIN reporting.dim_date dd        ON dd.date_key = fe.admission_date_key
JOIN reporting.dim_specialty ds   ON ds.specialty_sk = fe.specialty_sk
JOIN reporting.dim_visit_type dvt ON dvt.visit_type_sk = fe.visit_type_sk
GROUP BY dd.month_start_date, ds.specialty_sk, ds.specialty_name,
         dvt.visit_type_sk, dvt.visit_type_code
WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_agg_encounters_msv
    ON reporting.agg_encounters_month_specialty_visit (adm_month, specialty_sk, visit_type_sk);

COMMENT ON MATERIALIZED VIEW reporting.agg_encounters_month_specialty_visit IS 'Pre-computed Q1 busyness at exact reported grain (month x specialty x visit_type). distinct_patients is NOT additive across rows.';

CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.agg_dx_proc_pair_counts AS
SELECT d.diagnosis_sk,
       d.norm_icd10_code,
       d.icd10_description,
       p.procedure_sk,
       p.norm_cpt_code,
       p.cpt_description,
       COUNT(DISTINCT bdx.encounter_sk) AS encounter_count
FROM reporting.bridge_encounter_diagnosis bdx
JOIN reporting.bridge_encounter_procedure bp
  ON bp.encounter_sk = bdx.encounter_sk
JOIN reporting.dim_diagnosis d
  ON d.diagnosis_sk = bdx.diagnosis_sk
JOIN reporting.dim_procedure p
  ON p.procedure_sk = bp.procedure_sk
GROUP BY d.diagnosis_sk, d.norm_icd10_code, d.icd10_description,
         p.procedure_sk, p.norm_cpt_code, p.cpt_description
WITH NO DATA;

-- Unique index required for REFRESH MATERIALIZED VIEW CONCURRENTLY (non-blocking reads).
CREATE UNIQUE INDEX IF NOT EXISTS uq_agg_dx_proc_pair
    ON reporting.agg_dx_proc_pair_counts (diagnosis_sk, procedure_sk);

COMMENT ON MATERIALIZED VIEW reporting.agg_dx_proc_pair_counts IS 'Pre-computed network-wide diagnosis x procedure encounter co-occurrence counts (ADR-002 / ADR-003).';

CREATE MATERIALIZED VIEW IF NOT EXISTS reporting.agg_revenue_month_specialty AS
SELECT dd.month_start_date AS billing_month,
       ds.specialty_sk,
       ds.specialty_name,
       COUNT(*) AS billing_rows,
       COUNT(DISTINCT fb.encounter_id) AS distinct_encounters,
       ROUND(SUM(fb.charge_amount), 2) AS billed_revenue_charged,
       ROUND(SUM(fb.paid_amount), 2) AS collected_revenue_paid
FROM reporting.fact_billing fb
JOIN reporting.dim_date dd      ON dd.date_key = fb.billed_date_key
JOIN reporting.dim_specialty ds ON ds.specialty_sk = fb.specialty_sk
GROUP BY dd.month_start_date, ds.specialty_sk, ds.specialty_name
WITH NO DATA;

CREATE UNIQUE INDEX IF NOT EXISTS uq_agg_revenue_ms
    ON reporting.agg_revenue_month_specialty (billing_month, specialty_sk);

COMMENT ON MATERIALIZED VIEW reporting.agg_revenue_month_specialty IS 'Pre-computed Q4 monthly specialty revenue (billed & collected). Never joins diagnosis/procedure bridges.';
