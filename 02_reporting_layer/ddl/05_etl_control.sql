-- 05: Operational tables for refresh control, run logging, and quarantined data-quality rejects.

CREATE TABLE reporting.etl_run_log (
    run_id                    bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at                timestamptz NOT NULL DEFAULT now(),
    finished_at               timestamptz,
    status                    text NOT NULL CHECK (status IN ('running', 'success', 'skipped_locked', 'failed')),
    window_start              date,
    window_end                date,
    rows_loaded_dim_provider  integer NOT NULL DEFAULT 0,
    rows_loaded_fact_encounter integer NOT NULL DEFAULT 0,
    rows_loaded_fact_billing  integer NOT NULL DEFAULT 0,
    rows_rejected             integer NOT NULL DEFAULT 0,
    error_text                text
);

COMMENT ON TABLE reporting.etl_run_log IS 'Audit log of every reporting layer refresh run (status, window, row counts, errors).';

CREATE TABLE reporting.etl_control (
    lock_name                    text PRIMARY KEY,
    last_successful_run_id       bigint REFERENCES reporting.etl_run_log(run_id),
    last_successful_window_start date,
    last_successful_window_end   date,
    updated_at                   timestamptz NOT NULL DEFAULT now()
);

INSERT INTO reporting.etl_control (lock_name)
VALUES ('reporting_refresh')
ON CONFLICT (lock_name) DO NOTHING;

COMMENT ON TABLE reporting.etl_control IS 'Single-row refresh control/watermark record.';

CREATE TABLE reporting.etl_reject (
    reject_id     bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id        bigint REFERENCES reporting.etl_run_log(run_id),
    detected_at   timestamptz NOT NULL DEFAULT now(),
    source_table  text NOT NULL,
    source_pk     text NOT NULL,
    reason        text NOT NULL,
    payload       jsonb NOT NULL,
    CONSTRAINT uq_etl_reject_natural UNIQUE (source_table, source_pk, reason)
);

COMMENT ON TABLE reporting.etl_reject IS 'Quarantine/audit log of source anomalies (orphans, inverted dates, pre-DOB dates, duplicate suspects) rather than silent drops.';

CREATE TABLE reporting.etl_mv_status (
    mv_name          text PRIMARY KEY,
    status           text NOT NULL CHECK (status IN ('pending', 'running', 'success', 'failed')),
    last_started_at  timestamptz,
    last_finished_at timestamptz,
    row_count        integer NOT NULL DEFAULT 0
);

INSERT INTO reporting.etl_mv_status (mv_name, status) VALUES
    ('agg_encounters_month_specialty_visit', 'pending'),
    ('agg_dx_proc_pair_counts', 'pending'),
    ('agg_revenue_month_specialty', 'pending')
ON CONFLICT (mv_name) DO NOTHING;

COMMENT ON TABLE reporting.etl_mv_status IS 'Per-materialized-view refresh tracker so mid-step failures in 30_refresh_aggregates.sql identify any stale view.';
