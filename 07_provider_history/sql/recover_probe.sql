-- Evidence queries for provider department history (read-only against clinical.*).
SET search_path TO clinical, public;

-- 1. Find the upgrade cut-off: when does encounters.department_id start being populated?
SELECT '1. Upgrade cut-off by month' AS section;

SELECT DATE_TRUNC('month', admission_date)::date AS adm_month,
       COUNT(*) AS total_encounters,
       COUNT(department_id) AS with_dept_id,
       COUNT(*) FILTER (WHERE department_id IS NULL) AS null_dept_id,
       ROUND(100.0 * COUNT(department_id) / COUNT(*), 2) AS pct_populated
FROM encounters
GROUP BY 1
ORDER BY 1;

SELECT MIN(admission_date) FILTER (WHERE department_id IS NULL) AS min_null_date,
       MAX(admission_date) FILTER (WHERE department_id IS NULL) AS max_null_date,
       MIN(admission_date) FILTER (WHERE department_id IS NOT NULL) AS min_populated_date,
       MAX(admission_date) FILTER (WHERE department_id IS NOT NULL) AS max_populated_date
FROM encounters;

-- 2. Pre-/post-upgrade volume: how many encounters (and providers) fall on each side?
SELECT '2. Pre-/post-upgrade volume' AS section;

SELECT CASE WHEN e.admission_date < DATE '2025-07-01' THEN 'pre_upgrade (< 2025-07-01)'
            ELSE 'post_upgrade (>= 2025-07-01)' END AS period,
       COUNT(*) AS total_encounters,
       COUNT(e.department_id) AS populated_dept_encounters,
       COUNT(DISTINCT e.provider_id) AS distinct_encounter_provider_ids,
       COUNT(DISTINCT pr.provider_id) AS distinct_valid_providers
FROM encounters e
LEFT JOIN providers pr ON pr.provider_id = e.provider_id
GROUP BY 1
ORDER BY 1;

-- Check whether procedures.provider_id links to any encounter with department_id pre-upgrade
SELECT COUNT(*) AS pre_upgrade_procedures,
       COUNT(*) FILTER (WHERE e.department_id IS NOT NULL) AS pre_upgrade_procs_with_enc_dept
FROM procedures pc
JOIN encounters e ON e.encounter_id = pc.encounter_id
WHERE e.admission_date < DATE '2025-07-01';

-- 3. Providers observed in MORE THAN ONE department post-upgrade
SELECT '3. Multi-department providers post-upgrade' AS section;

WITH post_depts AS (
    SELECT e.provider_id,
           e.department_id,
           d.department_name,
           MIN(e.admission_date) AS first_seen,
           MAX(e.admission_date) AS last_seen,
           COUNT(*) AS enc_cnt
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    JOIN departments d ON d.department_id = e.department_id
    WHERE e.department_id IS NOT NULL
    GROUP BY e.provider_id, e.department_id, d.department_name
),
multi AS (
    SELECT provider_id,
           COUNT(*) AS dept_cnt,
           SUM(enc_cnt) AS total_post_enc,
           STRING_AGG(
               department_id || ':' || department_name || ' (' || first_seen || '..' || last_seen || ', n=' || enc_cnt || ')',
               ' -> ' ORDER BY first_seen, last_seen
           ) AS dept_timeline
    FROM post_depts
    GROUP BY provider_id
    HAVING COUNT(*) > 1
)
SELECT COUNT(*) AS multi_dept_providers,
       (SELECT COUNT(*) FROM providers) AS total_providers,
       ROUND(100.0 * COUNT(*) / (SELECT COUNT(*) FROM providers), 2) AS pct_of_providers,
       SUM(total_post_enc) AS post_encounters_for_movers
FROM multi;

WITH post_depts AS (
    SELECT e.provider_id,
           e.department_id,
           d.department_name,
           MIN(e.admission_date) AS first_seen,
           MAX(e.admission_date) AS last_seen,
           COUNT(*) AS enc_cnt
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    JOIN departments d ON d.department_id = e.department_id
    WHERE e.department_id IS NOT NULL
    GROUP BY e.provider_id, e.department_id, d.department_name
)
SELECT pd.provider_id,
       pr.department_id AS current_dept_id,
       STRING_AGG(
           pd.department_id || ':' || pd.department_name || ' [' || pd.first_seen || '..' || pd.last_seen || ', n=' || pd.enc_cnt || ']',
           ' | ' ORDER BY pd.first_seen, pd.last_seen
       ) AS observed_post_upgrade_depts
FROM post_depts pd
JOIN providers pr ON pr.provider_id = pd.provider_id
GROUP BY pd.provider_id, pr.department_id
HAVING COUNT(*) > 1
ORDER BY pd.provider_id
LIMIT 29;

-- 4. Does providers.department_id (current) match the provider's most recent encounter department? How often not?
SELECT '4. Current providers.department_id vs most recent post-upgrade encounter' AS section;

WITH ranked_post AS (
    SELECT e.provider_id,
           e.department_id AS last_enc_dept_id,
           e.admission_date AS last_enc_date,
           ROW_NUMBER() OVER (PARTITION BY e.provider_id ORDER BY e.admission_date DESC, e.encounter_id DESC) AS rn
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
)
SELECT COUNT(*) AS valid_providers_evaluated,
       COUNT(*) FILTER (WHERE rp.last_enc_dept_id = pr.department_id) AS matches_current,
       COUNT(*) FILTER (WHERE rp.last_enc_dept_id IS DISTINCT FROM pr.department_id) AS disagrees_with_current,
       ROUND(100.0 * COUNT(*) FILTER (WHERE rp.last_enc_dept_id IS DISTINCT FROM pr.department_id) / COUNT(*), 2) AS disagreement_pct
FROM ranked_post rp
JOIN providers pr ON pr.provider_id = rp.provider_id
WHERE rp.rn = 1;

-- 5. Pre-upgrade inference candidates: for providers with encounters before the cut-off, what evidence exists?
SELECT '5. Pre-upgrade inference candidates' AS section;

WITH pre_stats AS (
    SELECT e.provider_id,
           COUNT(*) AS pre_enc_cnt,
           COUNT(e.department_id) AS pre_nonnull_dept_cnt
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    WHERE e.admission_date < DATE '2025-07-01'
    GROUP BY e.provider_id
),
first_post AS (
    SELECT DISTINCT ON (e.provider_id)
           e.provider_id,
           e.department_id AS first_post_dept_id
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    WHERE e.department_id IS NOT NULL
    ORDER BY e.provider_id, e.admission_date ASC, e.encounter_id ASC
)
SELECT COUNT(*) AS providers_with_pre_enc,
       SUM(ps.pre_enc_cnt) AS total_pre_encounters_valid_prov,
       SUM(ps.pre_nonnull_dept_cnt) AS direct_pre_dept_evidence,
       COUNT(*) FILTER (WHERE fp.first_post_dept_id = pr.department_id) AS first_post_equals_current,
       COUNT(*) FILTER (WHERE fp.first_post_dept_id IS DISTINCT FROM pr.department_id) AS first_post_differs_from_current,
       SUM(ps.pre_enc_cnt) FILTER (WHERE fp.first_post_dept_id IS DISTINCT FROM pr.department_id) AS pre_encounters_where_rules_differ
FROM pre_stats ps
JOIN providers pr ON pr.provider_id = ps.provider_id
LEFT JOIN first_post fp ON fp.provider_id = ps.provider_id;

-- 6. HOLD-OUT VALIDATION: hide 2025-07-01..2025-12-31, infer backward from >= 2026-01-01 (and from current providers.department_id)
SELECT '6. Hold-out validation (2025-07-01..2025-12-31)' AS section;

WITH holdout_enc AS (
    SELECT e.encounter_id,
           e.provider_id,
           e.department_id AS actual_dept_id,
           pr.department_id AS current_dept_id
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    WHERE e.admission_date >= DATE '2025-07-01'
      AND e.admission_date < DATE '2026-01-01'
      AND e.department_id IS NOT NULL
),
later_first AS (
    SELECT DISTINCT ON (e.provider_id)
           e.provider_id,
           e.department_id AS later_first_dept_id
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    WHERE e.admission_date >= DATE '2026-01-01'
      AND e.department_id IS NOT NULL
    ORDER BY e.provider_id, e.admission_date ASC, e.encounter_id ASC
)
SELECT COUNT(*) AS holdout_encounters,
       COUNT(lf.later_first_dept_id) AS holdout_with_later_obs,
       COUNT(*) FILTER (WHERE h.actual_dept_id = lf.later_first_dept_id) AS backward_ext_matches,
       ROUND(100.0 * COUNT(*) FILTER (WHERE h.actual_dept_id = lf.later_first_dept_id) / NULLIF(COUNT(lf.later_first_dept_id), 0), 2) AS backward_ext_accuracy_pct,
       COUNT(*) FILTER (WHERE h.actual_dept_id = h.current_dept_id) AS current_dept_matches,
       ROUND(100.0 * COUNT(*) FILTER (WHERE h.actual_dept_id = h.current_dept_id) / COUNT(*), 2) AS current_dept_accuracy_pct
FROM holdout_enc h
LEFT JOIN later_first lf ON lf.provider_id = h.provider_id;

-- Hold-out broken down by providers who moved post-upgrade vs single-dept post-upgrade
WITH post_depts AS (
    SELECT provider_id, COUNT(DISTINCT department_id) AS cnt
    FROM encounters
    WHERE department_id IS NOT NULL
    GROUP BY provider_id
),
holdout_enc AS (
    SELECT e.encounter_id,
           e.provider_id,
           e.department_id AS actual_dept_id,
           pr.department_id AS current_dept_id,
           (pd.cnt > 1) AS is_post_mover
    FROM encounters e
    JOIN providers pr ON pr.provider_id = e.provider_id
    JOIN post_depts pd ON pd.provider_id = e.provider_id
    WHERE e.admission_date >= DATE '2025-07-01'
      AND e.admission_date < DATE '2026-01-01'
      AND e.department_id IS NOT NULL
),
later_first AS (
    SELECT DISTINCT ON (e.provider_id)
           e.provider_id,
           e.department_id AS later_first_dept_id
    FROM encounters e
    WHERE e.admission_date >= DATE '2026-01-01'
      AND e.department_id IS NOT NULL
    ORDER BY e.provider_id, e.admission_date ASC, e.encounter_id ASC
)
SELECT h.is_post_mover,
       COUNT(*) AS holdout_encounters,
       ROUND(100.0 * COUNT(*) FILTER (WHERE h.actual_dept_id = lf.later_first_dept_id) / NULLIF(COUNT(lf.later_first_dept_id), 0), 2) AS backward_ext_accuracy_pct,
       ROUND(100.0 * COUNT(*) FILTER (WHERE h.actual_dept_id = h.current_dept_id) / COUNT(*), 2) AS current_dept_accuracy_pct
FROM holdout_enc h
LEFT JOIN later_first lf ON lf.provider_id = h.provider_id
GROUP BY h.is_post_mover
ORDER BY h.is_post_mover;

-- 7. Moves that are invisible: providers with NO post-upgrade encounters / inactive / hired before upgrade
SELECT '7. Invisible moves and provider activity' AS section;

WITH prov_activity AS (
    SELECT pr.provider_id,
           pr.active,
           pr.hired_at,
           COUNT(e.encounter_id) FILTER (WHERE e.admission_date < DATE '2025-07-01') AS pre_enc,
           COUNT(e.encounter_id) FILTER (WHERE e.admission_date >= DATE '2025-07-01') AS post_enc
    FROM providers pr
    LEFT JOIN encounters e ON e.provider_id = pr.provider_id
    GROUP BY pr.provider_id, pr.active, pr.hired_at
)
SELECT COUNT(*) AS total_providers,
       COUNT(*) FILTER (WHERE NOT active) AS inactive_providers,
       COUNT(*) FILTER (WHERE post_enc = 0) AS providers_with_no_post_upgrade_enc,
       COUNT(*) FILTER (WHERE pre_enc = 0) AS providers_with_no_pre_upgrade_enc,
       COUNT(*) FILTER (WHERE hired_at < DATE '2025-07-01') AS hired_before_upgrade,
       MIN(hired_at) AS earliest_hire,
       MAX(hired_at) AS latest_hire
FROM prov_activity;
