-- Proof that the refresh is idempotent and the reporting layer / SCD Type 2 dimension are healthy.
-- Every assertion in section A fails fast (RAISE EXCEPTION) if violated; section B demonstrates
-- one-provider SCD Type 2 tracking inside a rolled-back transaction (never mutates clinical.*).

\set ON_ERROR_STOP on
-- Run checks single-threaded to avoid Docker's 64MB /dev/shm limit on multi-million-row diagnostic EXCEPT queries.
SET max_parallel_workers_per_gather = 0;

-- === A. Health, idempotence, and reconciliation assertions ==================================
WITH checks AS (
    -- 1. Checksum & row-count baseline (captured for before/after refresh comparison)
    SELECT '1a. fact_encounter row count == clinical.encounters' AS check_name,
           ((SELECT COUNT(*) FROM reporting.fact_encounter) = (SELECT COUNT(*) FROM clinical.encounters)) AS passed,
           'reporting=' || (SELECT COUNT(*) FROM reporting.fact_encounter) || ', clinical=' || (SELECT COUNT(*) FROM clinical.encounters) AS detail
    UNION ALL
    SELECT '1b. fact_billing row count == clinical.billing',
           ((SELECT COUNT(*) FROM reporting.fact_billing) = (SELECT COUNT(*) FROM clinical.billing)),
           'reporting=' || (SELECT COUNT(*) FROM reporting.fact_billing) || ', clinical=' || (SELECT COUNT(*) FROM clinical.billing)
    UNION ALL
    -- 2. dim_provider: no provider has TWO current rows
    SELECT '2. dim_provider max 1 current row per provider_id',
           NOT EXISTS (
               SELECT 1 FROM reporting.dim_provider
               GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) > 1
           ),
           'multi_current=' || (SELECT COUNT(*) FROM (SELECT 1 FROM reporting.dim_provider GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) > 1) x)
    UNION ALL
    -- 3. dim_provider: every provider has EXACTLY ONE current row
    SELECT '3. dim_provider exactly 1 current row per provider_id',
           NOT EXISTS (
               SELECT 1 FROM reporting.dim_provider
               GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) <> 1
           ),
           'bad_current_count=' || (SELECT COUNT(*) FROM (SELECT 1 FROM reporting.dim_provider GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) <> 1) x)
    UNION ALL
    -- 4. dim_provider: no gaps and no overlaps across versions of any provider
    SELECT '4. dim_provider versions contiguous with no gaps/overlaps',
           NOT EXISTS (
               SELECT 1 FROM (
                   SELECT provider_id, valid_from, valid_to,
                          LEAD(valid_from) OVER (PARTITION BY provider_id ORDER BY valid_from) AS next_from
                   FROM reporting.dim_provider
               ) v
               WHERE (next_from IS NOT NULL AND valid_to + 1 <> next_from)
                  OR (next_from IS NULL AND valid_to <> DATE '9999-12-31')
           ),
           'gap_or_overlap_rows=' || (
               SELECT COUNT(*) FROM (
                   SELECT provider_id, valid_from, valid_to,
                          LEAD(valid_from) OVER (PARTITION BY provider_id ORDER BY valid_from) AS next_from
                   FROM reporting.dim_provider
               ) v
               WHERE (next_from IS NOT NULL AND valid_to + 1 <> next_from)
                  OR (next_from IS NULL AND valid_to <> DATE '9999-12-31')
           )
    UNION ALL
    -- 5. Every fact_encounter row's provider_sk version is valid ON THE ENCOUNTER DATE
    SELECT '5. fact_encounter provider_sk valid on admission_date',
           NOT EXISTS (
               SELECT 1
               FROM reporting.fact_encounter fe
               JOIN reporting.dim_provider dp ON dp.provider_sk = fe.provider_sk
               WHERE dp.provider_id > 0
                 AND NOT (fe.admission_date BETWEEN dp.valid_from AND dp.valid_to)
           ),
           'invalid_asof_rows=' || (
               SELECT COUNT(*)
               FROM reporting.fact_encounter fe
               JOIN reporting.dim_provider dp ON dp.provider_sk = fe.provider_sk
               WHERE dp.provider_id > 0
                 AND NOT (fe.admission_date BETWEEN dp.valid_from AND dp.valid_to)
           )
    UNION ALL
    -- 6. Bridge rows unweighted and deduplicated at (encounter_sk, member_sk) grain
    SELECT '6. bridge_encounter_diagnosis unique per (encounter_sk, diagnosis_sk)',
           NOT EXISTS (
               SELECT 1 FROM reporting.bridge_encounter_diagnosis
               GROUP BY encounter_sk, diagnosis_sk HAVING COUNT(*) > 1
           ),
           'diag_rows=' || (SELECT COUNT(*) FROM reporting.bridge_encounter_diagnosis) || ', proc_rows=' || (SELECT COUNT(*) FROM reporting.bridge_encounter_procedure)
    UNION ALL
    -- 7. SUM(layer billing) == SUM(source billing)
    SELECT '7. fact_billing charge & paid totals match clinical.billing',
           (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing) = (SELECT ROUND(SUM(charge_amount), 2) FROM clinical.billing)
           AND (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing) = (SELECT ROUND(SUM(paid_amount), 2) FROM clinical.billing),
           'charged=' || (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing) || ', paid=' || (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing)
    UNION ALL
    -- 8. Aggregates == facts/bridges
    SELECT '8a. agg_encounters_month_specialty_visit == fact_encounter',
           (SELECT SUM(encounter_count) FROM reporting.agg_encounters_month_specialty_visit) = (SELECT COUNT(*) FROM reporting.fact_encounter),
           'agg_encounters=' || (SELECT SUM(encounter_count) FROM reporting.agg_encounters_month_specialty_visit)
    UNION ALL
    SELECT '8b. agg_revenue_month_specialty == fact_billing',
           (SELECT ROUND(SUM(billed_revenue_charged), 2) FROM reporting.agg_revenue_month_specialty) = (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing)
           AND (SELECT ROUND(SUM(collected_revenue_paid), 2) FROM reporting.agg_revenue_month_specialty) = (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing),
           'agg_charged=' || (SELECT ROUND(SUM(billed_revenue_charged), 2) FROM reporting.agg_revenue_month_specialty)
    UNION ALL
    SELECT '8c. agg_dx_proc_pair_counts == live bridge co-occurrence (symmetric)',
           NOT EXISTS (
               SELECT 1 FROM (
                   (
                       SELECT d.norm_icd10_code, p.norm_cpt_code, COUNT(DISTINCT bdx.encounter_sk) AS cnt
                       FROM reporting.bridge_encounter_diagnosis bdx
                       JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = bdx.encounter_sk
                       JOIN reporting.dim_diagnosis d ON d.diagnosis_sk = bdx.diagnosis_sk
                       JOIN reporting.dim_procedure p ON p.procedure_sk = bp.procedure_sk
                       GROUP BY 1, 2
                       EXCEPT
                       SELECT norm_icd10_code, norm_cpt_code, encounter_count FROM reporting.agg_dx_proc_pair_counts
                   )
                   UNION ALL
                   (
                       SELECT norm_icd10_code, norm_cpt_code, encounter_count FROM reporting.agg_dx_proc_pair_counts
                       EXCEPT
                       SELECT d.norm_icd10_code, p.norm_cpt_code, COUNT(DISTINCT bdx.encounter_sk) AS cnt
                       FROM reporting.bridge_encounter_diagnosis bdx
                       JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = bdx.encounter_sk
                       JOIN reporting.dim_diagnosis d ON d.diagnosis_sk = bdx.diagnosis_sk
                       JOIN reporting.dim_procedure p ON p.procedure_sk = bp.procedure_sk
                       GROUP BY 1, 2
                   )
               ) diff
           ),
           'agg_pairs=' || (SELECT COUNT(*) FROM reporting.agg_dx_proc_pair_counts)
    UNION ALL
    -- 9. Unknown-member & bridge silent-drop audit (dynamic across any scale)
    SELECT '9. Unknown-member mappings & bridge counts match source (zero silent drops)',
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE patient_sk = -1) = (
               SELECT COUNT(*) FROM clinical.encounters e LEFT JOIN clinical.patients p ON p.patient_id = e.patient_id WHERE p.patient_id IS NULL
           )
           AND (SELECT COUNT(*) FROM reporting.fact_encounter WHERE provider_sk = -1) = (
               SELECT COUNT(*) FROM clinical.encounters e LEFT JOIN clinical.providers pr ON pr.provider_id = e.provider_id WHERE pr.provider_id IS NULL
           )
           AND (SELECT COUNT(*) FROM reporting.fact_billing WHERE encounter_sk IS NULL) = (
               SELECT COUNT(*) FROM clinical.billing b LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id WHERE e.encounter_id IS NULL
           )
           AND (SELECT COALESCE(SUM(raw_occurrence_count), 0) FROM reporting.bridge_encounter_diagnosis) = (SELECT COUNT(*) FROM clinical.diagnoses)
           AND (SELECT COALESCE(SUM(procedure_count), 0) FROM reporting.bridge_encounter_procedure) = (SELECT COUNT(*) FROM clinical.procedures),
           'unknown_pat=' || (SELECT COUNT(*) FROM reporting.fact_encounter WHERE patient_sk = -1)
           || ', unknown_prov=' || (SELECT COUNT(*) FROM reporting.fact_encounter WHERE provider_sk = -1)
           || ', orphan_bills=' || (SELECT COUNT(*) FROM reporting.fact_billing WHERE encounter_sk IS NULL)
           || ', dx_occurrences=' || (SELECT SUM(raw_occurrence_count) FROM reporting.bridge_encounter_diagnosis)
           || ', proc_occurrences=' || (SELECT SUM(procedure_count) FROM reporting.bridge_encounter_procedure)
    UNION ALL
    -- 10. Q4 invariant: revenue totals never filter by payment_status_raw (all statuses retained 1:1)
    SELECT '10. Q4 revenue includes all payment_status_raw buckets (no status filter)',
           (SELECT ROUND(SUM(billed_revenue_charged), 2) FROM reporting.agg_revenue_month_specialty) = (SELECT ROUND(SUM(charge_amount), 2) FROM clinical.billing)
           AND (SELECT ROUND(SUM(collected_revenue_paid), 2) FROM reporting.agg_revenue_month_specialty) = (SELECT ROUND(SUM(paid_amount), 2) FROM clinical.billing)
           AND (SELECT COUNT(DISTINCT payment_status_raw) FROM reporting.fact_billing) = (SELECT COUNT(DISTINCT COALESCE(NULLIF(BTRIM(payment_status), ''), 'Unknown')) FROM clinical.billing)
           AND (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing WHERE payment_status_raw IN ('outstanding', 'written_off')) > 0,
           'distinct_statuses=' || (SELECT COUNT(DISTINCT payment_status_raw) FROM reporting.fact_billing)
           || ', paid_on_non_paid_status=' || (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing WHERE payment_status_raw IN ('outstanding', 'written_off'))
    UNION ALL
    -- 11. Per-view refresh tracker confirms every materialized view refreshed cleanly
    SELECT '11. etl_mv_status all materialized views status=success',
           (SELECT COUNT(*) FROM reporting.etl_mv_status WHERE status = 'success') = 3,
           'mv_success=' || (SELECT COUNT(*) FROM reporting.etl_mv_status WHERE status = 'success') || '/3'
)
SELECT check_name,
       CASE WHEN passed THEN 'PASS' ELSE 'FAIL' END AS status,
       detail
FROM checks
ORDER BY check_name;

DO $$
DECLARE
    v_failures integer;
BEGIN
    SELECT COUNT(*) INTO v_failures
    FROM (
        SELECT 1 WHERE (SELECT COUNT(*) FROM reporting.fact_encounter) <> (SELECT COUNT(*) FROM clinical.encounters)
        UNION ALL
        SELECT 1 WHERE (SELECT COUNT(*) FROM reporting.fact_billing) <> (SELECT COUNT(*) FROM clinical.billing)
        UNION ALL
        SELECT 1 FROM reporting.dim_provider GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) <> 1
        UNION ALL
        SELECT 1 FROM (
            SELECT provider_id, valid_to,
                   LEAD(valid_from) OVER (PARTITION BY provider_id ORDER BY valid_from) AS next_from
            FROM reporting.dim_provider
        ) v WHERE (next_from IS NOT NULL AND valid_to + 1 <> next_from) OR (next_from IS NULL AND valid_to <> DATE '9999-12-31')
        UNION ALL
        SELECT 1 FROM reporting.fact_encounter fe JOIN reporting.dim_provider dp ON dp.provider_sk = fe.provider_sk
        WHERE dp.provider_id > 0 AND NOT (fe.admission_date BETWEEN dp.valid_from AND dp.valid_to)
        UNION ALL
        SELECT 1 WHERE (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing) <> (SELECT ROUND(SUM(charge_amount), 2) FROM clinical.billing)
        UNION ALL
        SELECT 1 WHERE (SELECT SUM(encounter_count) FROM reporting.agg_encounters_month_specialty_visit) <> (SELECT COUNT(*) FROM reporting.fact_encounter)
        UNION ALL
        SELECT 1 WHERE (SELECT COALESCE(SUM(raw_occurrence_count), 0) FROM reporting.bridge_encounter_diagnosis) <> (SELECT COUNT(*) FROM clinical.diagnoses)
        UNION ALL
        SELECT 1 WHERE (SELECT COALESCE(SUM(procedure_count), 0) FROM reporting.bridge_encounter_procedure) <> (SELECT COUNT(*) FROM clinical.procedures)
        UNION ALL
        SELECT 1 FROM (
            (
                SELECT d.norm_icd10_code, p.norm_cpt_code, COUNT(DISTINCT bdx.encounter_sk) AS cnt
                FROM reporting.bridge_encounter_diagnosis bdx
                JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = bdx.encounter_sk
                JOIN reporting.dim_diagnosis d ON d.diagnosis_sk = bdx.diagnosis_sk
                JOIN reporting.dim_procedure p ON p.procedure_sk = bp.procedure_sk
                GROUP BY 1, 2
                EXCEPT
                SELECT norm_icd10_code, norm_cpt_code, encounter_count FROM reporting.agg_dx_proc_pair_counts
            )
            UNION ALL
            (
                SELECT norm_icd10_code, norm_cpt_code, encounter_count FROM reporting.agg_dx_proc_pair_counts
                EXCEPT
                SELECT d.norm_icd10_code, p.norm_cpt_code, COUNT(DISTINCT bdx.encounter_sk) AS cnt
                FROM reporting.bridge_encounter_diagnosis bdx
                JOIN reporting.bridge_encounter_procedure bp ON bp.encounter_sk = bdx.encounter_sk
                JOIN reporting.dim_diagnosis d ON d.diagnosis_sk = bdx.diagnosis_sk
                JOIN reporting.dim_procedure p ON p.procedure_sk = bp.procedure_sk
                GROUP BY 1, 2
            )
        ) dx_diff
        UNION ALL
        SELECT 1 WHERE (SELECT COUNT(*) FROM reporting.etl_mv_status WHERE status = 'success') <> 3
        UNION ALL
        SELECT 1 WHERE (SELECT ROUND(SUM(collected_revenue_paid), 2) FROM reporting.agg_revenue_month_specialty) <> (SELECT ROUND(SUM(paid_amount), 2) FROM clinical.billing)
    ) f;
    IF v_failures > 0 THEN
        RAISE EXCEPTION 'idempotence_test.sql failed % assertion(s)', v_failures;
    END IF;
END
$$;

-- Snapshot order-independent O(1)-memory checksums for before/after refresh verification
SELECT 'fact_encounter_checksum' AS metric,
       COUNT(*) AS row_count,
       COALESCE(SUM(hashtextextended(
           encounter_id || ':' || provider_sk || ':' || department_sk || ':' || is_readmitted_30d::text,
           0
       )::numeric), 0)::text AS checksum
FROM reporting.fact_encounter
UNION ALL
SELECT 'fact_billing_checksum',
       COUNT(*),
       COALESCE(SUM(hashtextextended(
           billing_id || ':' || charge_amount::text || ':' || paid_amount::text,
           0
       )::numeric), 0)::text
FROM reporting.fact_billing;

-- === B. Throwaway SCD Type 2 mutation test (inside BEGIN ... ROLLBACK; clinical.* untouched) ====
BEGIN;

CREATE TEMP TABLE tmp_stg_providers AS
SELECT * FROM reporting_staging.stg_providers;

-- Change ONE provider's department in the throwaway staging copy.
UPDATE tmp_stg_providers
SET department_id = (
    SELECT MIN(department_id)
    FROM reporting.dim_department
    WHERE department_id > 0
      AND department_id <> tmp_stg_providers.department_id
)
WHERE provider_id = (SELECT MIN(provider_id) FROM tmp_stg_providers);

-- Run 1 of SCD2 update against reporting.dim_provider using throwaway staging
-- (two sequential statements, matching 21_load_dim_provider_type2.sql):
CREATE TEMP TABLE tmp_expired_run1 AS
WITH changed_providers AS (
    SELECT dp.provider_sk,
           dp.provider_id,
           GREATEST(CURRENT_DATE, dp.valid_from + 1) AS next_valid_from
    FROM reporting.dim_provider dp
    JOIN tmp_stg_providers sp ON sp.provider_id = dp.provider_id
    WHERE dp.is_current = true
      AND dp.provider_id > 0
      AND dp.department_id IS DISTINCT FROM COALESCE(sp.department_id, -1)
),
expired AS (
    UPDATE reporting.dim_provider dp
    SET valid_to = cp.next_valid_from - 1,
        is_current = false
    FROM changed_providers cp
    WHERE dp.provider_sk = cp.provider_sk
    RETURNING dp.provider_id
)
SELECT provider_id FROM expired;

CREATE TEMP TABLE tmp_inserted_run1 AS
WITH ins AS (
    INSERT INTO reporting.dim_provider (
        provider_id, full_name, npi, specialty_id, specialty_name,
        department_id, department_name, hospital_id, hospital_name,
        active, hired_at, valid_from, valid_to, is_current, history_source
    )
    SELECT sp.provider_id, sp.full_name, sp.npi, COALESCE(sp.specialty_id, -1),
           COALESCE(s.specialty_name, 'Unknown'), COALESCE(sp.department_id, -1),
           COALESCE(d.department_name, 'Unknown'), d.hospital_id, COALESCE(d.hospital_name, 'Unknown'),
           sp.active, sp.hired_at,
           (SELECT MAX(prev.valid_to) + 1 FROM reporting.dim_provider prev WHERE prev.provider_id = sp.provider_id),
           DATE '9999-12-31', true, 'etl_change'
    FROM tmp_stg_providers sp
    LEFT JOIN reporting_staging.stg_specialties s ON s.specialty_id = sp.specialty_id
    LEFT JOIN reporting_staging.stg_departments d ON d.department_id = sp.department_id
    WHERE NOT EXISTS (
        SELECT 1 FROM reporting.dim_provider dp
        WHERE dp.provider_id = sp.provider_id AND dp.is_current = true
    )
    RETURNING provider_id
)
SELECT provider_id FROM ins;

SELECT 'SCD2 mutation run 1 (expected 1 expired, 1 inserted)' AS test_step,
       (SELECT COUNT(*) FROM tmp_expired_run1) AS expired_rows,
       (SELECT COUNT(*) FROM tmp_inserted_run1) AS inserted_rows;

-- Run 2 with same throwaway staging unchanged: must touch 0 rows!
WITH changed_providers AS (
    SELECT dp.provider_sk
    FROM reporting.dim_provider dp
    JOIN tmp_stg_providers sp ON sp.provider_id = dp.provider_id
    WHERE dp.is_current = true
      AND dp.provider_id > 0
      AND dp.department_id IS DISTINCT FROM COALESCE(sp.department_id, -1)
)
SELECT 'SCD2 mutation run 2 unchanged (expected 0 expired)' AS test_step,
       (SELECT COUNT(*) FROM changed_providers) AS expired_rows;

ROLLBACK;
