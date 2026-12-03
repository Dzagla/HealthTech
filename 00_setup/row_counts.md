<!--
  WHAT GOES HERE: the eight row counts printed at the end of load.sql, for the SAMPLE extract,
  and later the counts after scale_up.py at default factor and at 3x.
  You will quote database size in the findings memo. A measured figure beats the brief's estimate.
  Also record: date, PostgreSQL version, `\dt+ clinical.*` sizes.
-->

| Table | Sample rows | Default-factor rows | 3x-factor rows |
|---|---|---|---|
| specialties | 12 | | |
| departments | 33 | | |
| providers | 318 | | |
| patients | 40520 | | |
| encounters | 138688 | | |
| diagnoses | 255612 | | |
| procedures | 126377 | | |
| billing | 136612 | | |

Date recorded: 2026-12-03
Server check: `SELECT version();` -> PostgreSQL 16.16 (Debian 16.16-1.pgdg13+1)
Total DB size at sample scale: `SELECT pg_size_pretty(pg_database_size(current_database()));` -> 88MB
Shared buffer: 128MB
Table sizes (`\dt+ clinical.*` at sample scale): `diagnoses` 22 MB, `encounters` 12 MB, `procedures` 12 MB, `billing` 10 MB, `patients` 3240 kB, `providers` 56 kB, `departments` 16 kB, `specialties` 16 kB.
