-- Q2 against reporting.*: network-wide diagnosis x procedure combinations.
-- Reads pre-computed reporting.agg_dx_proc_pair_counts (built from deduplicated bridges using
-- COUNT(DISTINCT encounter_sk) per ADR-002 and ADR-003).
-- Column represents encounters where both occurred (co-occurrence, not causation or treatment link).

SELECT norm_icd10_code,
       icd10_description,
       norm_cpt_code,
       cpt_description,
       encounter_count AS encounters_where_both_occurred
FROM reporting.agg_dx_proc_pair_counts
ORDER BY encounter_count DESC, norm_icd10_code, norm_cpt_code;
