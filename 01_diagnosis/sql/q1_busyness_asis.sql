-- Q1 AS-IS (against clinical.* only): How busy is each specialty, month by month?
-- Output wanted: month x specialty x visit_type -> encounter count AND distinct patients.
--
-- Decisions documented in findings_memo.md:
--   * Month: admission_date (0 NULL, 0 future, 0 out-of-window dates in extract).
--   * Specialty: encounters.specialty_id (encounter-level front-end specialty, covers the 240
--     orphan-provider encounters; differs from providers.specialty_id on 1.01% of encounters).
--     LEFT JOIN preserves any unmapped specialty under 'Unknown'.
--   * Distinct patients: COUNT(DISTINCT e.patient_id) per month x specialty x visit_type;
--     cannot be summed across rows/months, and ~431-462 duplicate patient records slightly inflate it.
--   * visit_type normalised via LOWER(BTRIM(...)) (3 clean values in sample extract).
--
-- TIMING RULES: run with \o /dev/null and \timing on. NEVER wrap in count(*), NEVER add LIMIT.
-- Record via 03_measurement/measure.sh (median of warm runs + 1 cold run, scale factor beside it).

SELECT DATE_TRUNC('month', e.admission_date)::date AS adm_month,
       COALESCE(s.specialty_name, 'Unknown') AS specialty_name,
       LOWER(BTRIM(e.visit_type)) AS visit_type,
       COUNT(*) AS encounter_count,
       COUNT(DISTINCT e.patient_id) AS distinct_patients
FROM clinical.encounters e
LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1, 2, 3
ORDER BY 1, 2, 3;
