#!/usr/bin/env bash
# Block 14: prove it works from a FRESH load, end to end, with no hand-fixing.
# Steps (fill in; every step must be non-interactive and exit non-zero on failure):
#   1. docker compose down -v           (destroy volume: truly fresh)
#   2. docker compose up -d; wait for healthy
#   3. load schema.sql + load.sql       (clinical extract)
#   4. build reporting DDL              (make reporting)
#   5. first full refresh               (make refresh)
#   6. second refresh immediately       (idempotence: no change)
#   7. run tests/idempotence_test.sql   (all checks pass)
#   8. run the four layer queries       (return rows; spot-check one number vs the as-is query)
# Never print or echo the password. Use .env only.
set -euo pipefail
cd "$(dirname "$0")/.."
echo "TODO: implement the steps above, then run: bash tests/fresh_load_e2e.sh"
exit 1
