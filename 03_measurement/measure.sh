#!/usr/bin/env bash
# Measurement harness: median of N warm runs + 1 cold run, one query file at a time.
# Follows the course's two honesty rules:
#   * the REAL statement is run, output discarded (\o /dev/null), server time from \timing.
#     NEVER wrapped in count(*), NEVER given a LIMIT.
#   * scale factor is part of the label of every result.
#
# Usage:   03_measurement/measure.sh <query.sql> <label> <scale_factor> [warm_runs=5]
# Example: 03_measurement/measure.sh 01_diagnosis/sql/q1_busyness_asis.sql q1_asis 1 5
# Output:  appends a CSV row to 03_measurement/results/timings.csv and saves the plan to 03_measurement/plans/
#
# Cold run: restarts the container's PostgreSQL (empties shared_buffers; the OS cache may still be warm:
#   state that caveat in the report). Adjust COLD_METHOD if you prefer another way, and document it.
# Password: never needed here, psql runs inside the container as the configured user.

set -euo pipefail
cd "$(dirname "$0")/.."
# shellcheck disable=SC1091
set -a; source .env; set +a

QUERY_FILE="${1:?query file}"; LABEL="${2:?label}"; SCALE="${3:?scale factor}"; WARM="${4:-5}"
COMPOSE="docker compose -f source/docker-compose.yml --env-file .env"
PSQL="$COMPOSE exec -T ${DB_SERVICE:-db} psql -U $POSTGRES_USER -d $POSTGRES_DB -X -q -v ON_ERROR_STOP=1"
OUT=03_measurement/results/timings.csv
mkdir -p 03_measurement/results 03_measurement/plans
[ -f "$OUT" ] || echo "label,scale_factor,run_type,run_no,ms,timestamp" > "$OUT"

time_one () {  # echoes elapsed ms as reported by the server (\timing)
  { printf '\\timing on\n\\o /dev/null\n'; cat "$QUERY_FILE"; } \
    | $PSQL 2>&1 | grep -E '^Time:' | tail -1 | awk '{print $2}'
}

# --- cold run -----------------------------------------------------------------
COLD_METHOD="restart"   # Container restart clears PostgreSQL shared_buffers (see measurement_report.md)
$COMPOSE restart "${DB_SERVICE:-db}" >/dev/null
until $COMPOSE exec -T "${DB_SERVICE:-db}" pg_isready -U "$POSTGRES_USER" >/dev/null 2>&1; do sleep 1; done
ms=$(time_one); echo "$LABEL,$SCALE,cold,1,$ms,$(date -Is)" >> "$OUT"; echo "cold: ${ms} ms"

# --- warm runs ----------------------------------------------------------------
vals=()
for i in $(seq 1 "$WARM"); do
  ms=$(time_one); vals+=("$ms"); echo "$LABEL,$SCALE,warm,$i,$ms,$(date -Is)" >> "$OUT"; echo "warm $i: ${ms} ms"
done
median=$(printf '%s\n' "${vals[@]}" | sort -n | awk '{a[NR]=$1} END{print (NR%2)?a[(NR+1)/2]:(a[NR/2]+a[NR/2+1])/2}')
echo "MEDIAN warm (${WARM} runs): ${median} ms  | label=$LABEL scale=$SCALE"

# --- plan (EXPLAIN ANALYZE really runs the query; fine for SELECTs. NEVER do this on a DELETE you care about) ---
{ printf 'EXPLAIN (ANALYZE, BUFFERS)\n'; cat "$QUERY_FILE"; } | $PSQL > "03_measurement/plans/${LABEL}_sf${SCALE}.txt" 2>&1 || true
echo "plan saved: 03_measurement/plans/${LABEL}_sf${SCALE}.txt"
