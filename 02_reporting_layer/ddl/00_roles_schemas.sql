-- 00: Schemas and roles. Runs first.
-- CONSTRAINT: the clinical schema is NEVER touched. The reporting layer only READS from clinical.*.
--
-- Architecture choice: separate schemas (`reporting`, `reporting_staging`) inside the SAME PostgreSQL
-- database (`healthtech`), rather than a separate database, because PostgreSQL cannot join natively
-- across databases without extra moving parts (dblink / postgres_fdw; brief forbids new products).
-- Strict schema-level roles enforce read-only source access and isolate analysts from clinical.*.

DROP SCHEMA IF EXISTS reporting_staging CASCADE;
DROP SCHEMA IF EXISTS reporting CASCADE;

CREATE SCHEMA reporting;
CREATE SCHEMA reporting_staging;

-- Built-in PostgreSQL contrib extension used for SCD Type 2 non-overlapping range exclusion constraint.
CREATE EXTENSION IF NOT EXISTS btree_gist;

COMMENT ON SCHEMA reporting IS 'Star schema reporting layer (dimensions, facts, bridges, ETL control).';
COMMENT ON SCHEMA reporting_staging IS 'UNLOGGED staging copies cleaned from clinical.* during refresh.';

-- Least-privilege roles (NOLOGIN roles; no passwords stored in SQL).
DO $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_etl') THEN
        CREATE ROLE reporting_etl NOLOGIN;
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'reporting_reader') THEN
        CREATE ROLE reporting_reader NOLOGIN;
    END IF;
END
$$;

-- Least-privilege schemas & roles: block direct PUBLIC / reader DML so reporting.* writes flow through reporting_etl (90_refresh_all.sql).
REVOKE ALL ON SCHEMA clinical FROM PUBLIC, reporting_etl, reporting_reader;
REVOKE ALL ON SCHEMA reporting FROM PUBLIC, reporting_reader;
REVOKE ALL ON SCHEMA reporting_staging FROM PUBLIC, reporting_reader;

GRANT USAGE ON SCHEMA clinical TO reporting_etl;
GRANT SELECT ON ALL TABLES IN SCHEMA clinical TO reporting_etl;

GRANT ALL ON SCHEMA reporting_staging TO reporting_etl;
GRANT ALL ON SCHEMA reporting TO reporting_etl;

-- Analyst role: strictly READ-ONLY on reporting.*, zero access to clinical.* or reporting_staging.*, zero DML writes.
GRANT USAGE ON SCHEMA reporting TO reporting_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting
    GRANT SELECT ON TABLES TO reporting_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting
    REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON TABLES FROM PUBLIC, reporting_reader;
ALTER DEFAULT PRIVILEGES IN SCHEMA reporting_staging
    REVOKE ALL ON TABLES FROM PUBLIC, reporting_reader;
