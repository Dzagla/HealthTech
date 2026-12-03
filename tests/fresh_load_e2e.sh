#!/usr/bin/env bash
# Block 14: prove it works from a FRESH load, end to end, with no hand-fixing.
# Never prints or echoes POSTGRES_PASSWORD; reads connection config from .env only.
set -euo pipefail
cd "$(dirname "$0")/.."

# Load .env silently
set -a
# shellcheck disable=SC1091
source .env
set +a

COMPOSE="docker compose -f source/docker-compose.yml --env-file .env"
SVC="${DB_SERVICE:-db}"
PSQL="$COMPOSE exec -T $SVC psql -U $POSTGRES_USER -d $POSTGRES_DB -X -v ON_ERROR_STOP=1"

run_refresh() {
  local step
  # Stream each ETL step in exact dependency order (24 before 23 for FK integrity)
  for step in \
    02_reporting_layer/load/10_staging.sql \
    02_reporting_layer/load/20_load_dim_date.sql \
    02_reporting_layer/load/21_load_dim_provider_type2.sql \
    02_reporting_layer/load/22_load_dim_other.sql \
    02_reporting_layer/load/24_load_fact_encounter.sql \
    02_reporting_layer/load/23_load_bridges.sql \
    02_reporting_layer/load/30_refresh_aggregates.sql; do
    echo "   -> $step"
    $PSQL -q < "$step" >/dev/null
  done

  $PSQL -q -c "
    INSERT INTO reporting.etl_run_log (
      finished_at, status, window_start, window_end,
      rows_loaded_dim_provider, rows_loaded_fact_encounter, rows_loaded_fact_billing, rows_rejected
    )
    VALUES (
      now(), 'success', DATE '1900-01-01', DATE '9999-12-31',
      (SELECT COUNT(*) FROM reporting.dim_provider WHERE provider_id > 0),
      (SELECT COUNT(*) FROM reporting.fact_encounter),
      (SELECT COUNT(*) FROM reporting.fact_billing),
      (SELECT COUNT(*) FROM reporting.etl_reject)
    );
  " >/dev/null
}

snapshot_checksums() {
  $PSQL -tAc "
    SELECT (SELECT COUNT(*) FROM reporting.fact_encounter) || '|' ||
           (SELECT COALESCE(SUM(hashtextextended(encounter_id || ':' || provider_sk || ':' || department_sk || ':' || is_readmitted_30d::text, 0)::numeric), 0) FROM reporting.fact_encounter) || '|' ||
           (SELECT COUNT(*) FROM reporting.fact_billing) || '|' ||
           (SELECT ROUND(SUM(charge_amount), 2) FROM reporting.fact_billing) || '|' ||
           (SELECT ROUND(SUM(paid_amount), 2) FROM reporting.fact_billing);
  "
}

echo "1. Destroying container & volume for a truly fresh start..."
$COMPOSE down -v

echo "2. Starting PostgreSQL container and waiting for healthy..."
$COMPOSE up -d
ready=0
for _ in $(seq 1 30); do
  if $COMPOSE exec -T "$SVC" pg_isready -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null 2>&1; then
    ready=1
    break
  fi
  sleep 1
done
[ "$ready" -eq 1 ] || { echo "ERROR: Postgres did not become ready in time"; exit 1; }

echo "3. Loading clinical extract (/schema.sql + /load.sql)..."
$PSQL -q -f /schema.sql >/dev/null
$PSQL -q -f /load.sql >/dev/null

echo "4. Building reporting layer DDL (02_reporting_layer/ddl/*.sql)..."
for ddl in 02_reporting_layer/ddl/*.sql; do
  echo "   -> $ddl"
  $PSQL -q < "$ddl" >/dev/null
done

echo "5. Running first full refresh..."
run_refresh
snap1=$(snapshot_checksums)
echo "   Snapshot 1: $snap1"

echo "6. Running second full refresh immediately (idempotence check)..."
run_refresh
snap2=$(snapshot_checksums)
echo "   Snapshot 2: $snap2"
if [ "$snap1" != "$snap2" ]; then
  echo "ERROR: Second refresh changed data! ($snap1 != $snap2)"
  exit 1
fi
echo "   PASS: Snapshot 1 == Snapshot 2"

echo "7. Running tests/idempotence_test.sql..."
$PSQL < tests/idempotence_test.sql

echo "8. Running Q1-Q4 reporting layer queries and spot-checking parity vs as-is..."
for q in \
  02_reporting_layer/queries/q1_busyness_layer.sql \
  02_reporting_layer/queries/q2_dx_proc_pairs_layer.sql \
  02_reporting_layer/queries/q3_readmissions_layer.sql \
  02_reporting_layer/queries/q4_revenue_layer.sql; do
  rows=$($PSQL -tAc "SELECT COUNT(*) FROM ($(sed '/^--/d' "$q" | tr '\n' ' ' | sed 's/;[[:space:]]*$//')) t;")
  echo "   -> $q returned $rows rows"
  [ "$rows" -gt 0 ] || { echo "ERROR: $q returned 0 rows"; exit 1; }
done

spot_delta=$($PSQL -tAc "
  WITH asis_q4 AS (SELECT ROUND(SUM(charge_amount), 2) AS chg, ROUND(SUM(paid_amount), 2) AS pd FROM clinical.billing),
       lyr_q4  AS (SELECT ROUND(SUM(billed_revenue_charged), 2) AS chg, ROUND(SUM(collected_revenue_paid), 2) AS pd FROM reporting.agg_revenue_month_specialty),
       asis_q2 AS (SELECT COUNT(*) AS cnt FROM (SELECT UPPER(REPLACE(BTRIM(d.icd10_code), '.', '')), UPPER(BTRIM(p.cpt_code)), COUNT(DISTINCT e.encounter_id) FROM clinical.diagnoses d JOIN clinical.encounters e ON e.encounter_id = d.encounter_id JOIN clinical.procedures p ON p.encounter_id = e.encounter_id GROUP BY 1, 2) x),
       lyr_q2  AS (SELECT COUNT(*) AS cnt FROM reporting.agg_dx_proc_pair_counts)
  SELECT CASE
           WHEN (SELECT chg FROM asis_q4) = (SELECT chg FROM lyr_q4)
            AND (SELECT pd  FROM asis_q4) = (SELECT pd  FROM lyr_q4)
            AND (SELECT cnt FROM asis_q2) = (SELECT cnt FROM lyr_q2)
           THEN 'PASS' ELSE 'FAIL'
         END;
")
echo "   Spot-check parity (Q4 revenue & Q2 pair count vs clinical.*): $spot_delta"
[ "$spot_delta" = "PASS" ] || exit 1

echo "ALL E2E CHECKS PASSED."
