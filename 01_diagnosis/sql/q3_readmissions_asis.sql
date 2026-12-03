-- Q3 AS-IS: Which specialties keep readmitting patients?
-- Definition given: a readmission = a discharge followed by a NEW encounter for the SAME patient within 30 days.
--
-- Holes documented in findings_memo.md (F-02):
--   * Index scope restricted to closed inpatient stays (visit_type = 'inpatient') with valid dates
--     (discharge_date IS NOT NULL AND discharge_date >= admission_date).
--   * Excludes index discharges where readmission is impossible/planned/transfer:
--     discharge_disposition NOT IN ('expired', 'planned_readmission', 'transferred').
--   * Excludes right-censored index discharges in the final 30 days of the extract window
--     (discharge_date <= max_extract_date - 30) so every index stay has a full 30-day follow-up window.
--   * Next encounter is identified per patient_id via LEAD() over all encounters ordered by
--     (admission_date, encounter_id); excludes overlapping starts (next_admission_date < discharge_date)
--     and checks 0..30 calendar days from discharge_date to next_admission_date.
--   * Attributes readmissions to the index encounter's specialty (encounters.specialty_id).
--   * Caveat: 431-462 duplicate patient records split longitudinal histories across IDs.

WITH max_date AS (
    SELECT MAX(COALESCE(discharge_date, admission_date)) AS max_extract_date
    FROM clinical.encounters
),
ordered_encounters AS (
    SELECT e.encounter_id,
           e.patient_id,
           e.specialty_id,
           LOWER(BTRIM(e.visit_type)) AS visit_type,
           e.admission_date,
           e.discharge_date,
           LOWER(BTRIM(e.discharge_disposition)) AS discharge_disposition,
           LEAD(e.admission_date) OVER (
               PARTITION BY e.patient_id
               ORDER BY e.admission_date, e.encounter_id
           ) AS next_admission_date
    FROM clinical.encounters e
    WHERE e.patient_id IS NOT NULL
),
eligible_index AS (
    SELECT o.encounter_id,
           o.specialty_id,
           CASE
               WHEN o.next_admission_date IS NOT NULL
                AND o.next_admission_date >= o.discharge_date
                AND o.next_admission_date <= o.discharge_date + 30
               THEN 1 ELSE 0
           END AS is_readmitted_30d
    FROM ordered_encounters o
    CROSS JOIN max_date m
    WHERE o.visit_type = 'inpatient'
      AND o.discharge_date IS NOT NULL
      AND o.discharge_date >= o.admission_date
      AND o.discharge_disposition NOT IN ('expired', 'planned_readmission', 'transferred')
      AND o.discharge_date <= m.max_extract_date - 30
)
SELECT COALESCE(s.specialty_name, 'Unknown') AS specialty_name,
       COUNT(*) AS eligible_index_discharges,
       SUM(ei.is_readmitted_30d) AS readmissions_30d,
       ROUND(100.0 * SUM(ei.is_readmitted_30d) / NULLIF(COUNT(*), 0), 2) AS readmission_rate_pct
FROM eligible_index ei
LEFT JOIN clinical.specialties s ON s.specialty_id = ei.specialty_id
GROUP BY 1
ORDER BY readmission_rate_pct DESC, eligible_index_discharges DESC;
