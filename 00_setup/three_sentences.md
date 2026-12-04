# Architecture choice: separate schema vs. separate database

Date: 02nd December 2026

Before (3 sentences):
1. The reporting layer should be a separate database.
2. The star schema can be tailored for the reporting and data is batched from the clinical to the reporting DB at the end of the day and this would be scheduled so that nobody needs to rerun it. This satisfies no writes, and minimal load at a quiet hour.
3. This means reports can be a day out of date or even more when refresh fails. There would be duplication of data and increased storage requirements.

Now (after the lab):
- Separate schemas (`reporting` and `reporting_staging`) inside the SAME PostgreSQL database (`healthtech`), enforced by read-only source permissions (`reporting_etl` with `SELECT`-only on `clinical.*`) and analyst isolation (`reporting_reader` restricted to `reporting.*`), rather than a separate database.
- What changed my mind / confirmed it: PostgreSQL cannot join natively across separate databases without extra extensions (`dblink`/`postgres_fdw`, violating *"no new products"*), while schema-level isolation plus the scheduled 02:00 UTC `90_refresh_all.sql` batch satisfies *"no writes, minimal quiet-hour load"* (`105 s` at `4×`, `398 s` at `12×`) inside one database; meanwhile my pre-lab trade-off (#3) was confirmed—nightly refreshes carry up to 24h staleness and add reporting storage (`120 MB` at `1×`, `473 MB` at `4×`, `1,425 MB` at `12×`).
