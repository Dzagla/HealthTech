-- Q1 against reporting.*: encounters + distinct patients by specialty x month x visit_type.
-- Reads pre-computed reporting.agg_encounters_month_specialty_visit (built from fact_encounter + dim_date
-- + dim_specialty + dim_visit_type; added after fact-table scan spilled 5976kB sorting COUNT(DISTINCT patient_sk)).
-- Distinct patients cannot be summed across rows/months.
-- Parity note: matches q1_busyness_asis.sql on encounter_count across all 864 groups; differs by -1 on
-- distinct_patients in 7 groups where 2 orphan patient_ids share a bucket and collapse to patient_sk = -1.

SELECT adm_month,
       specialty_name,
       visit_type,
       encounter_count,
       distinct_patients,
       'Non-additive across rows; orphan patient_ids share patient_sk=-1' AS distinct_patients_caveat
FROM reporting.agg_encounters_month_specialty_visit
ORDER BY 1, 2, 3;
