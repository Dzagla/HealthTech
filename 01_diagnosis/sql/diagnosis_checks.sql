-- DATA DIAGNOSIS PROBES (read-only, against clinical.*). One block per hypothesis from schema_permits.md.
-- For every probe record: the number, the denominator, and what it would do to Q1-Q4 if ignored.
-- Rank by RISK in findings_memo.md: (wrongness of a leadership number) x (how many rows) x (how silently).
-- Remember: some oddities are deliberate/harmless. If a finding costs nothing left alone, say so; do not "fix" it.
SET search_path TO clinical, public;

-- === A. Referential integrity (no FKs declared) =========================================
-- TODO: per relationship, count child rows whose parent is missing AND child rows where the FK is NULL.
--   encounters.patient_id -> patients | encounters.provider_id -> providers | encounters.department_id -> departments
--   encounters.specialty_id -> specialties | providers.specialty_id | providers.department_id
--   diagnoses.encounter_id | procedures.encounter_id | procedures.provider_id | billing.encounter_id -> encounters
-- Pattern (LEFT JOIN ... WHERE parent IS NULL), report count and % of child table.

-- === B. Duplicates / "looks unique but is not" ==========================================
-- TODO: same patient entered twice (name + dob + sex)? same provider (npi) twice? duplicate encounters
--   (same patient, provider, admission_date)? duplicate diagnosis rows within an encounter? duplicate billing?
-- Also: is npi unique? Are there NULL/blank npi values?

-- === C. NULLs and the system upgrade ====================================================
-- TODO: encounters.department_id NULL: is it a clean cut-off date (the upgrade) or scattered?
--   Find the date the column starts being populated. (This feeds 07_provider_history.)
--   encounters.discharge_date NULL by visit_type and age of encounter (never closed vs outpatient has none, legitimately).
--   Other NULL columns: counts for each.

-- === D. Free text / coding drift ========================================================
-- TODO: SELECT DISTINCT visit_type, sex, admission_source, discharge_disposition, payer_type, payment_status
--   with counts: how many spellings of the "same" value? (case, whitespace, abbreviations)
--   icd10_code: pattern check vs ICD-10 shape, case/whitespace, dotted vs undotted, same code with different descriptions.
--   cpt_code: 5-digit pattern, descriptions per code.

-- === E. Dates ===========================================================================
-- TODO: discharge_date < admission_date; dates in the future; admission before patient registered_at or
--   before DOB; provider hired_at after the encounters they supposedly handled; encounters outside the
--   documented two-year window; diagnosed_at / performed_at / billed_at outside encounter dates.

-- === F. Denormalised copy: encounters.specialty_id ======================================
-- TODO: does encounters.specialty_id equal providers.specialty_id for the same encounter? How often not?
--   Which is "right"? (Could be a legitimate difference: provider consulting outside own specialty.)

-- === G. Money ===========================================================================
-- TODO: NULL/negative/zero charge_amount; paid_amount > charge_amount; payment_status vs paid_amount consistency;
--   billing rows per encounter distribution; billed_at before admission_date.

-- === H. Provider department history (feeds Constraint 4) ================================
-- TODO: how many providers' current department differs from the department on their encounters?
--   Does encounters.department_id (post-upgrade) show providers working in more than one department?
--   See 07_provider_history/sql/recover_probe.sql for the full evidence trail.
