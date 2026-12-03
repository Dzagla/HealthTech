<!--
  WHAT GOES HERE: the eight row counts printed at the end of load.sql, for the SAMPLE extract,
  and later the counts after scale_up.py at default factor (4x) and at 3x default (12x).
-->

| Table | Sample rows | Default-factor rows (`4×`) | 3x-factor rows (`12×`) |
|---|---:|---:|---:|
| specialties | 12 | 12 | 12 |
| departments | 33 | 33 | 33 |
| providers | 318 | 318 | 318 |
| patients | 40,520 | 162,080 | 486,240 |
| encounters | 138,688 | 554,752 | 1,664,256 |
| diagnoses | 255,612 | 1,022,448 | 3,067,344 |
| procedures | 126,377 | 505,508 | 1,516,524 |
| billing | 136,612 | 546,448 | 1,639,344 |

Date recorded: 2026-12-03
Server check: `SELECT version();` -> PostgreSQL 16.16 (Debian 16.16-1.pgdg13+1)
Total clinical DB size at each scale:
- Sample (`1×`): `88 MB` (`diagnoses` 22 MB, `encounters` 12 MB, `procedures` 12 MB, `billing` 10 MB, `patients` 3240 kB, `providers` 56 kB, `departments` 16 kB, `specialties` 16 kB)
- Default factor (`4×`): `319 MB` clinical (`1,043 MB` total DB with `473 MB` `reporting.*` schema)
- 3× default factor (`12×`): `935 MB` clinical (`3,109 MB` total DB with `1,425 MB` `reporting.*` schema)
Shared buffer: 128MB
