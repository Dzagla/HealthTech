<!--
  WHAT GOES HERE (Learning Path ch.0 and topic 13):
  Date + three sentences answering: should the reporting layer be a separate SCHEMA in the same
  database, or a separate DATABASE? Write it BEFORE you know the answer. Do not edit it later.
  After the lab, append "Now:" with your updated answer and one line on what changed your mind.
  Hint on what to weigh (don't just copy): the brief says "clinical database is never touched",
  same PostgreSQL infrastructure, no new products, 1 CPU / 1 GB server. Does a separate schema in
  the SAME database satisfy "never touched"? Think about shared resources, permissions, cross-database
  reads in PostgreSQL (hint: they are not native), and what a refresh needs to read.
-->

Date: 02nd December 2026

Before (3 sentences):
1. The reporting layer should be a separate database 
2. The star schema can be tailored for the reporting and data is batched from the clinical to the reporting DB at the end of the day and this would be scheduled so that nobody needs to rerun it. This satisfies no writes, and minimal load at a quiet hour.
3. This means reports can be a day out of date or even more when refresh fails. There would be duplication of data and increased storage requirements.

Now (after the lab):
- Separate schemas (`reporting` and `reporting_staging`) inside the SAME PostgreSQL database (`healthtech`), enforced by read-only source permissions (`reporting_etl` with `SELECT`-only on `clinical.*`) and analyst isolation (`reporting_reader` restricted to `reporting.*`), rather than a separate database.
- What changed my mind / confirmed it: PostgreSQL cannot join natively across separate databases without extra extensions (`dblink`/`postgres_fdw`, violating *"no new products"*), while schema-level isolation keeps `clinical.*` untouched and off-peak 02:00 UTC staging reads light; meanwhile my pre-lab trade-off (#3) was confirmed—nightly refreshes carry up to 24h staleness and add `120 MB` of reporting storage.
