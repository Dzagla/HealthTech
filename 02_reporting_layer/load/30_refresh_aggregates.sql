-- LOAD 30: Refresh pre-computed aggregates (must run outside a transaction block for CONCURRENTLY).
-- On initial WITH NO DATA load, populates non-concurrently; on all subsequent runs, refreshes CONCURRENTLY
-- using unique indexes so dashboard readers never block.

SELECT EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'reporting' AND c.relname = 'agg_encounters_month_specialty_visit' AND c.relispopulated
) AS agg_enc_pop,
EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'reporting' AND c.relname = 'agg_dx_proc_pair_counts' AND c.relispopulated
) AS agg_dx_pop,
EXISTS (
    SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname = 'reporting' AND c.relname = 'agg_revenue_month_specialty' AND c.relispopulated
) AS agg_rev_pop \gset

\if :agg_enc_pop
REFRESH MATERIALIZED VIEW CONCURRENTLY reporting.agg_encounters_month_specialty_visit;
\else
REFRESH MATERIALIZED VIEW reporting.agg_encounters_month_specialty_visit;
\endif

\if :agg_dx_pop
REFRESH MATERIALIZED VIEW CONCURRENTLY reporting.agg_dx_proc_pair_counts;
\else
REFRESH MATERIALIZED VIEW reporting.agg_dx_proc_pair_counts;
\endif

\if :agg_rev_pop
REFRESH MATERIALIZED VIEW CONCURRENTLY reporting.agg_revenue_month_specialty;
\else
REFRESH MATERIALIZED VIEW reporting.agg_revenue_month_specialty;
\endif

ANALYZE reporting.agg_encounters_month_specialty_visit;
ANALYZE reporting.agg_dx_proc_pair_counts;
ANALYZE reporting.agg_revenue_month_specialty;
