-- Q1 AS-IS (against clinical.* only): How busy is each specialty, month by month?
-- Output wanted: month x specialty x visit_type -> encounter count AND distinct patients.
--
-- TODO (you write it). Things the query has to decide, and that you must justify in the findings memo:
--   * Which month? admission_date? What about NULL dates / future dates / out-of-window dates?
--   * Which specialty? encounters.specialty_id is a front-end denormalised copy; providers.specialty_id
--     is the provider's CURRENT specialty. Do they agree? Which would you trust, and why?
--   * Distinct patients: per month x specialty x visit_type, COUNT(DISTINCT patient_id). Note the
--     distinct patients do NOT add up across rows/months. Say so in the report.
--   * Duplicate patients (same person, two ids) would inflate this. Check (see diagnosis_checks.sql).
--   * Normalise visit_type spelling before grouping or document that you did not.
--
-- TIMING RULES: run with \o /dev/null and \timing on. NEVER wrap in count(*), NEVER add LIMIT.
-- Record via 03_measurement/measure.sh (median of warm runs + 1 cold run, scale factor beside it).
SET search_path TO clinical, public;

-- <your query here>
