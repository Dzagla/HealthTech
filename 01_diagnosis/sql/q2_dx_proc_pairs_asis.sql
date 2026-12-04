-- Q2 AS-IS: What conditions and treatments go together? Network-wide diagnosis x procedure combinations.
--
-- Shape: (icd10_code, icd10_description, cpt_code, cpt_description) -> distinct ENCOUNTERS in which both appear.
-- Decisions documented in findings_memo.md:
--   * Uses COUNT(DISTINCT e.encounter_id) to avoid diagnosis x procedure cross-product inflation
--     and duplicate (encounter_id, icd10_code) rows (2,100 extra rows).
--   * Includes all coded diagnoses (primary + secondary) as co-occurrence within an encounter
--     (not causation or temporal sequence).
--   * Normalises icd10_code (UPPER + strip whitespace + strip '.') so dotted and undotted forms
--     (e.g. C50.911 vs C50911) collapse to the 20 canonical codes; cpt_code normalised with UPPER(BTRIM(...)).
--   * Description pick: MIN(d.icd10_description) / MIN(p.cpt_description) deterministically selects one
--     alphabetical label per normalised code when dotted/undotted variants collapse (verified 1:1 per canonical
--     code in this extract; a source extract with conflicting text per code would pick lexicographically lowest).
--   * Joins through clinical.encounters to ensure valid encounter scope (0 orphan diagnoses/procedures in sample).

SELECT UPPER(REPLACE(BTRIM(d.icd10_code), '.', '')) AS norm_icd10_code,
       MIN(d.icd10_description) AS icd10_description,
       UPPER(BTRIM(p.cpt_code)) AS norm_cpt_code,
       MIN(p.cpt_description) AS cpt_description,
       COUNT(DISTINCT e.encounter_id) AS encounter_count
FROM clinical.diagnoses d
JOIN clinical.encounters e ON e.encounter_id = d.encounter_id
JOIN clinical.procedures p ON p.encounter_id = e.encounter_id
GROUP BY 1, 3
ORDER BY encounter_count DESC, norm_icd10_code, norm_cpt_code;
