-- Q4 AS-IS: Where does the money come from? Revenue by specialty by month, from billing.
--
-- Decisions documented in findings_memo.md (F-01, F-07):
--   * Reports BOTH charge_amount (billed) and paid_amount (collected); NEVER filters by
--     billing.payment_status because payment_status contradicts dollar amounts across all 4 labels.
--   * Month: COALESCE(e.admission_date, b.billed_at) (billed_at and admission_date fall in the
--     same month on 100% of joined bills; fallback retains the 311 orphan billing rows).
--   * Specialty: encounters.specialty_id via LEFT JOIN so the 311 orphan bills (636,177.56 charged, currency unverified)
--     appear under 'Unknown' rather than silently disappearing.
--   * Never joins through diagnoses or procedures when summing money (avoids double-counting).

SELECT DATE_TRUNC('month', COALESCE(e.admission_date, b.billed_at))::date AS billing_month,
       COALESCE(s.specialty_name, 'Unknown') AS specialty_name,
       COUNT(*) AS billing_rows,
       COUNT(DISTINCT b.encounter_id) AS distinct_encounters,
       ROUND(SUM(b.charge_amount), 2) AS total_charged,
       ROUND(SUM(b.paid_amount), 2) AS total_paid
FROM clinical.billing b
LEFT JOIN clinical.encounters e ON e.encounter_id = b.encounter_id
LEFT JOIN clinical.specialties s ON s.specialty_id = e.specialty_id
GROUP BY 1, 2
ORDER BY 1, total_charged DESC;
