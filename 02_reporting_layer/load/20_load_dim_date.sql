-- LOAD 20: dim_date. Idempotent calendar population from observed staging bounds + 2 years growth headroom.

BEGIN;

-- Unknown / unclosed / invalid-date sentinel row (date_key = -1).
INSERT INTO reporting.dim_date (
    date_key, full_date, year_num, quarter_num, month_num, month_start_date,
    month_name, iso_week, day_of_week, day_name, is_weekend, fiscal_year, fiscal_quarter
)
VALUES (
    -1, NULL, NULL, NULL, NULL, NULL,
    'Unknown', NULL, NULL, 'Unknown', false, NULL, NULL
)
ON CONFLICT (date_key) DO NOTHING;

WITH bounds AS (
    SELECT LEAST(
               COALESCE((SELECT MIN(admission_date) FROM reporting_staging.stg_encounters), CURRENT_DATE),
               COALESCE((SELECT MIN(billed_at) FROM reporting_staging.stg_billing), CURRENT_DATE)
           ) AS min_d,
           GREATEST(
               COALESCE((SELECT MAX(admission_date) FROM reporting_staging.stg_encounters), CURRENT_DATE),
               COALESCE((SELECT MAX(discharge_date) FROM reporting_staging.stg_encounters WHERE NOT has_invalid_dates), CURRENT_DATE),
               COALESCE((SELECT MAX(billed_at) FROM reporting_staging.stg_billing), CURRENT_DATE),
               CURRENT_DATE
           ) + INTERVAL '730 days' AS max_d
),
dates AS (
    SELECT gs::date AS d
    FROM bounds b,
         generate_series(b.min_d, b.max_d::date, INTERVAL '1 day') AS gs
)
INSERT INTO reporting.dim_date (
    date_key, full_date, year_num, quarter_num, month_num, month_start_date,
    month_name, iso_week, day_of_week, day_name, is_weekend, fiscal_year, fiscal_quarter
)
SELECT TO_CHAR(d, 'YYYYMMDD')::integer AS date_key,
       d AS full_date,
       EXTRACT(YEAR FROM d)::smallint AS year_num,
       EXTRACT(QUARTER FROM d)::smallint AS quarter_num,
       EXTRACT(MONTH FROM d)::smallint AS month_num,
       DATE_TRUNC('month', d)::date AS month_start_date,
       TO_CHAR(d, 'Mon YYYY') AS month_name,
       EXTRACT(WEEK FROM d)::smallint AS iso_week,
       EXTRACT(ISODOW FROM d)::smallint AS day_of_week,
       BTRIM(TO_CHAR(d, 'Day')) AS day_name,
       (EXTRACT(ISODOW FROM d) IN (6, 7)) AS is_weekend,
       -- Fiscal year assumed Jul-Jun (unverified; documented in 02_reporting_layer/ddl/01_dimensions.sql).
       CASE WHEN EXTRACT(MONTH FROM d) >= 7 THEN EXTRACT(YEAR FROM d)::smallint + 1
            ELSE EXTRACT(YEAR FROM d)::smallint END AS fiscal_year,
       CASE WHEN EXTRACT(MONTH FROM d) >= 7 THEN ((EXTRACT(MONTH FROM d)::smallint - 7) / 3) + 1
            ELSE ((EXTRACT(MONTH FROM d)::smallint + 5) / 3) + 1 END AS fiscal_quarter
FROM dates
ON CONFLICT (date_key) DO NOTHING;

COMMIT;
