-- LOAD 90: Single entry point for scheduled and manual refreshes.
-- Orchestrates: lock -> 10 (staging) -> 20 (dim_date) -> 21 (dim_provider SCD2) -> 22 (other dims)
--            -> 24 (fact_encounter + fact_billing) -> 23 (bridges) -> 30 (aggregates) -> unlock.
-- Note on order: 24 runs before 23 because bridges enforce foreign keys to fact_encounter(encounter_sk).
-- Uses \ir so includes resolve relative to this file whether run on host or copied into the container.
--
-- Usage:
--   psql ... -f 02_reporting_layer/load/90_refresh_all.sql
--   (Optional window: -v window_start='2026-07-01' -v window_end='2026-08-31')

\set ON_ERROR_STOP on

\if :{?window_start}
\else
\set window_start '1900-01-01'
\endif
\if :{?window_end}
\else
\set window_end '9999-12-31'
\endif

-- 1. Concurrency guard: advisory lock 42004200 prevents overlapping refreshes (missed run > corrupted window).
SELECT pg_try_advisory_lock(42004200) AS got_lock \gset

\if :got_lock

INSERT INTO reporting.etl_run_log (status, window_start, window_end)
VALUES ('running', DATE :'window_start', DATE :'window_end')
RETURNING run_id \gset

-- Temporarily disable ON_ERROR_STOP during guarded steps so any step failure logs status='failed',
-- rolls back cleanly, releases the advisory lock, and then exits non-zero.
\set ON_ERROR_STOP off

\ir 10_staging.sql
\if :ERROR
\else
  \ir 20_load_dim_date.sql
\endif
\if :ERROR
\else
  \ir 21_load_dim_provider_type2.sql
\endif
\if :ERROR
\else
  \ir 22_load_dim_other.sql
\endif
\if :ERROR
\else
  \ir 24_load_fact_encounter.sql
\endif
\if :ERROR
\else
  \ir 23_load_bridges.sql
\endif
\if :ERROR
\else
  \ir 30_refresh_aggregates.sql
\endif

\if :ERROR
  SELECT :'LAST_ERROR_MESSAGE' AS last_err \gset
  ROLLBACK;
  UPDATE reporting.etl_mv_status
  SET status = 'failed', last_finished_at = now()
  WHERE status = 'running';
  UPDATE reporting.etl_run_log
  SET finished_at = now(),
      status      = 'failed',
      error_text  = :'last_err'
  WHERE run_id = :run_id;
  SELECT pg_advisory_unlock(42004200);
  \set ON_ERROR_STOP on
  DO $$ BEGIN RAISE EXCEPTION 'Refresh aborted: error logged in reporting.etl_run_log'; END $$;
\else
  \set ON_ERROR_STOP on
  UPDATE reporting.etl_run_log
  SET finished_at                = now(),
      status                     = 'success',
      rows_loaded_dim_provider   = (SELECT COUNT(*) FROM reporting.dim_provider WHERE provider_id > 0),
      rows_loaded_fact_encounter = (SELECT COUNT(*) FROM reporting.fact_encounter),
      rows_loaded_fact_billing   = (SELECT COUNT(*) FROM reporting.fact_billing),
      rows_rejected              = (SELECT COUNT(*) FROM reporting.etl_reject)
  WHERE run_id = :run_id;

  UPDATE reporting.etl_control
  SET last_successful_run_id       = :run_id,
      last_successful_window_start = DATE :'window_start',
      last_successful_window_end   = DATE :'window_end',
      updated_at                   = now()
  WHERE lock_name = 'reporting_refresh';

  SELECT pg_advisory_unlock(42004200);
\endif

\else

INSERT INTO reporting.etl_run_log (finished_at, status, window_start, window_end, error_text)
VALUES (now(), 'skipped_locked', DATE :'window_start', DATE :'window_end',
        'Skipped: another refresh holds advisory lock 42004200');
\set ON_ERROR_STOP on
DO $$ BEGIN RAISE EXCEPTION 'Skipped: another refresh holds advisory lock 42004200'; END $$;

\endif
