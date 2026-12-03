-- Q3 against reporting.*: 30-day readmission rate by specialty.
-- Uses partial index ix_fact_enc_readm_eligible (WHERE is_eligible_readm_index).
-- Index scope: closed valid inpatient stays excluding expired, planned_readmission, transferred,
-- and right-censored discharges in the final 30 days of the extract. Shows numerator and denominator.

SELECT ds.specialty_name,
       COUNT(*) AS eligible_index_discharges,
       COUNT(*) FILTER (WHERE fe.is_readmitted_30d) AS readmissions_30d,
       ROUND(100.0 * COUNT(*) FILTER (WHERE fe.is_readmitted_30d) / NULLIF(COUNT(*), 0), 2) AS readmission_rate_pct
FROM reporting.fact_encounter fe
JOIN reporting.dim_specialty ds ON ds.specialty_sk = fe.specialty_sk
WHERE fe.is_eligible_readm_index
GROUP BY ds.specialty_name
ORDER BY readmission_rate_pct DESC, eligible_index_discharges DESC;
