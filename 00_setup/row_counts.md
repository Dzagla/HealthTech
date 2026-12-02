<!--
  WHAT GOES HERE: the eight row counts printed at the end of load.sql, for the SAMPLE extract,
  and later the counts after scale_up.py at default factor and at 3x.
  You will quote database size in the findings memo. A measured figure beats the brief's estimate.
  Also record: date, PostgreSQL version, `\dt+ clinical.*` sizes.
-->

| Table | Sample rows | Default-factor rows | 3x-factor rows |
|---|---|---|---|
| specialties | | | |
| departments | | | |
| providers | | | |
| patients | | | |
| encounters | | | |
| diagnoses | | | |
| procedures | | | |
| billing | | | |

Server check: `SELECT version();` ->
Total DB size at each scale: `SELECT pg_size_pretty(pg_database_size(current_database()));` ->
