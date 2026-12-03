-- DELIVERABLE 5: Daily Trust & Data-Quality Scorecard (read-only reporting views + runnable check).
-- Creates reporting.v_refresh_health and reporting.v_data_quality_scorecard (granted to reporting_reader),
-- then prints the live scorecard so Dr Mensah and analysts know BEFORE a meeting whether numbers are trustworthy.

CREATE OR REPLACE VIEW reporting.v_refresh_health AS
WITH latest AS (
    SELECT run_id, started_at, finished_at, status, window_start, window_end,
           rows_loaded_dim_provider, rows_loaded_fact_encounter, rows_loaded_fact_billing,
           rows_rejected, error_text
    FROM reporting.etl_run_log
    ORDER BY run_id DESC
    LIMIT 1
),
last_ok AS (
    SELECT MAX(finished_at) AS last_success_at
    FROM reporting.etl_run_log
    WHERE status = 'success'
)
SELECT l.run_id AS latest_run_id,
       l.status AS latest_status,
       l.started_at,
       l.finished_at,
       ROUND(EXTRACT(EPOCH FROM (now() - ok.last_success_at)) / 3600.0, 2) AS hours_since_last_success,
       l.rows_loaded_fact_encounter,
       l.rows_loaded_fact_billing,
       l.rows_rejected,
       CASE
           WHEN l.status = 'success' AND EXTRACT(EPOCH FROM (now() - ok.last_success_at)) <= 93600 THEN 'GREEN'
           WHEN l.status = 'skipped_locked' AND EXTRACT(EPOCH FROM (now() - ok.last_success_at)) <= 93600 THEN 'AMBER'
           ELSE 'RED'
       END AS freshness_signal,
       l.error_text
FROM latest l
CROSS JOIN last_ok ok;

COMMENT ON VIEW reporting.v_refresh_health IS 'Freshness and latest ETL run status signal (GREEN/AMBER/RED) for pre-meeting checks.';

CREATE OR REPLACE VIEW reporting.v_data_quality_scorecard AS
WITH src AS (
    SELECT (SELECT COUNT(*) FROM clinical.encounters) AS src_encounters,
           (SELECT COUNT(*) FROM clinical.billing) AS src_billing,
           (SELECT ROUND(SUM(charge_amount), 2) FROM clinical.billing) AS src_charged,
           (SELECT ROUND(SUM(paid_amount), 2) FROM clinical.billing) AS src_paid
),
rep AS (
    SELECT (SELECT COUNT(*) FROM reporting.fact_encounter) AS rep_encounters,
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE patient_sk = -1) AS orphan_patient_encounters,
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE provider_sk = -1) AS orphan_provider_encounters,
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE department_sk = -1) AS pre_upgrade_or_unknown_dept_encounters,
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE has_invalid_dates) AS inverted_date_encounters,
           (SELECT COUNT(*) FROM reporting.fact_encounter WHERE is_open_encounter) AS open_encounters,
           (SELECT COUNT(*) FROM reporting.fact_billing) AS rep_billing,
           (SELECT COUNT(*) FROM reporting.fact_billing WHERE is_orphan_encounter) AS orphan_billing_rows,
           (SELECT ROUND(COALESCE(SUM(charge_amount) FILTER (WHERE is_orphan_encounter), 0), 2) FROM reporting.fact_billing) AS orphan_billing_charged,
           (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing) AS rep_charged,
           (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing) AS rep_paid,
           (SELECT COUNT(*) FROM reporting.dim_provider WHERE provider_id > 0 AND is_current) AS current_providers,
           (SELECT COUNT(*) FROM reporting.dim_provider dp JOIN reporting.fact_encounter fe ON fe.provider_sk = dp.provider_sk WHERE dp.history_source = 'observed_from_encounters') AS enc_observed_dept_history,
           (SELECT COUNT(*) FROM reporting.dim_provider dp JOIN reporting.fact_encounter fe ON fe.provider_sk = dp.provider_sk WHERE dp.history_source = 'inferred_from_first_observed') AS enc_inferred_dept_history
)
SELECT '1. Encounter tie-out (reporting vs clinical)' AS check_domain,
       rep.rep_encounters::text || ' / ' || src.src_encounters::text AS measured_value,
       CASE WHEN rep.rep_encounters = src.src_encounters THEN 'PASS' ELSE 'FAIL' END AS status,
       'Orphans preserved via Unknown (-1): ' || rep.orphan_patient_encounters || ' patient, ' || rep.orphan_provider_encounters || ' provider' AS notes
FROM src, rep
UNION ALL
SELECT '2. Billing dollar tie-out (charged / paid)',
       '$' || rep.rep_charged::text || ' / $' || rep.rep_paid::text,
       CASE WHEN rep.rep_charged = src.src_charged AND rep.rep_paid = src.src_paid THEN 'PASS' ELSE 'FAIL' END,
       rep.orphan_billing_rows || ' orphan bills ($' || rep.orphan_billing_charged || ') preserved under Unknown specialty'
FROM src, rep
UNION ALL
SELECT '3. Encounter date & open-stay exceptions',
       rep.inverted_date_encounters::text || ' inverted, ' || rep.open_encounters::text || ' open',
       CASE WHEN rep.inverted_date_encounters = 0 THEN 'PASS' ELSE 'WARN' END,
       'Excluded from eligible 30-day readmission denominator; logged in reporting.etl_reject'
FROM rep
UNION ALL
SELECT '4. Provider department history coverage',
       rep.enc_observed_dept_history || ' observed / ' || rep.enc_inferred_dept_history || ' inferred',
       CASE WHEN NOT EXISTS (
           SELECT 1 FROM reporting.dim_provider GROUP BY provider_id HAVING COUNT(*) FILTER (WHERE is_current) <> 1
       ) THEN 'PASS' ELSE 'FAIL' END,
       rep.pre_upgrade_or_unknown_dept_encounters || ' pre-upgrade encounters have NULL clinical department_id'
FROM rep
UNION ALL
SELECT '5. Quarantined anomaly audit (etl_reject)',
       (SELECT COUNT(*) FROM reporting.etl_reject)::text || ' quarantined rows',
       'INFO',
       (SELECT STRING_AGG(reason || '=' || cnt, ', ' ORDER BY reason)
        FROM (SELECT reason, COUNT(*) AS cnt FROM reporting.etl_reject GROUP BY reason) r)
FROM rep;

COMMENT ON VIEW reporting.v_data_quality_scorecard IS 'Daily trust & reconciliation scorecard comparing reporting.* against clinical.* and surfacing quarantined anomalies.';

GRANT SELECT ON reporting.v_refresh_health, reporting.v_data_quality_scorecard TO reporting_reader;

-- Print current trust output
SELECT * FROM reporting.v_refresh_health;
SELECT * FROM reporting.v_data_quality_scorecard ORDER BY check_domain;
