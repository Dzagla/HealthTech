-- Q3 AS-IS: Which specialties keep readmitting patients?
-- Definition given: a readmission = a discharge followed by a NEW encounter for the SAME patient within 30 days.
-- Dr Mensah asked: "Tell me if that definition has holes." Document them. Candidates to test with data:
--   * discharge_date is NULL where the encounter was never closed -> no discharge to measure from.
--   * Does it apply to outpatient/emergency visits, or only inpatient discharges? (an outpatient visit has no real "discharge")
--   * Which specialty gets the blame: the index (first) encounter's, or the readmitting encounter's?
--   * Planned/scheduled returns (e.g. chemo, follow-ups) counted as readmissions? discharge_disposition (transfer, death, left AMA)?
--   * Same-day returns / overlapping encounters / discharge_date < admission_date (bad dates).
--   * Duplicate patient records hide readmissions (same person, two patient_ids).
--   * 30 days: inclusive or exclusive? calendar days from discharge_date to next admission_date?
--   * Patients who died, or whose follow-up falls outside the extract window (right-censoring at the end of the data).
--   * Denominator: readmission rate = readmissions / what? (index discharges per specialty). State it.
--
-- TODO (you write it). Hint on method: window functions (LEAD) per patient ordered by admission_date; be
-- careful about what the as-is query cost is on a table with no indexes (this is the "not under an hour" pain).
SET search_path TO clinical, public;

-- <your query here>
