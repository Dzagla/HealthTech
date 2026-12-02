-- Q2 AS-IS: What conditions and treatments go together? Network-wide diagnosis x procedure combinations.
--
-- TODO (you write it). Shape: (icd10_code, cpt_code) -> number of ENCOUNTERS in which both appear.
-- Traps to think about and document:
--   * diagnoses and procedures both hang off encounter_id. Joining diagnoses -> encounters <- procedures
--     makes a diagnosis x procedure cross product per encounter. Count DISTINCT encounters, not rows,
--     or you count the same encounter many times (see "Counting things twice", topic 7 continued).
--   * Which diagnoses count: all, or is_primary only? State the choice.
--   * icd10_code is hand-entered: case, whitespace, dots (E11.9 vs E119), invalid codes. Count how many
--     distinct raw codes collapse to the same normalised code before you trust the ranking.
--   * Orphans: diagnoses/procedures whose encounter_id does not exist in encounters.
--   * A diagnosis and a procedure in the same encounter "go together" only by co-occurrence, not
--     causation or sequence. Say so in the memo.
SET search_path TO clinical, public;

-- <your query here>
