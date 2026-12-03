<!--
  Log of scaled dataset generation and fresh database loads at default factor (4x) and 3x default (12x).
-->

| Step | Command | Started | Finished | Wall-clock |
|---|---|---|---|---|
| Generate default factor (`4×`) | `python scale_up.py` (in `source/`, `--factor 4`) | 2026-12-03T07:45:43Z | 2026-12-03T07:46:06Z | 22.93 s (`12s` write + verify) |
| Load default factor (`4×`) | Fresh `down -v` + `/schema.sql` + `\copy` `data_scaled_4/*.csv` + `ANALYZE` | 2026-12-03T07:49:33Z | 2026-12-03T07:49:55Z | 22 s |
| Refresh reporting (`4×`) | Full `reporting` ETL (`10 -> 20 -> 21 -> 22 -> 24 -> 23 -> 30`) | — | — | 105 s (`1m 45s`) |
| Generate 3× (`12×`) | `python scale_up.py --factor 12` (in `source/`) | 2026-12-03T07:46:06Z | 2026-12-03T07:47:31Z | 85.42 s (`51s` write + verify) |
| Load 3× (`12×`) | Fresh `down -v` + `/schema.sql` + `\copy` `data_scaled_12/*.csv` + `ANALYZE` | 2026-12-03T07:54:26Z | 2026-12-03T07:55:29Z | 63 s (`1m 03s`) |
| Refresh reporting (`12×`) | Full `reporting` ETL (`10 -> 20 -> 21 -> 22 -> 24 -> 23 -> 30`) | — | — | 398 s (`6m 38s`) |

## Scale & Design Notes (`source/scale_up.py`)
- **`DEFAULT_FACTOR = 4` (`554,752` encounters) & `3× = 12` (`1,664,256` encounters):** Matches the brief's ~500k encounters baseline and tests 3× future growth (~1.66M encounters).
- **Patients grow with encounters (default, `--keep-patients` omitted):** Keeps visits/patient constant (`3.42` -> `3.42`) and 30-day return rate stable (`24.26%` -> `23.78%` at `4×`, `23.63%` at `12×`) so Q3's clinical behaviour doesn't artificially mutate.
- **Line-ending note on Windows:** Sample CSVs use `LF`, while Python `csv.writer` on Windows writes `CRLF` in cloned copies; loading via `tr -d '\r' | psql -c "\copy ... FROM STDIN"` normalized line endings cleanly without altering `source/scale_up.py`.
- **Database sizes:** `4×` = `319 MB` clinical / `473 MB` reporting / `1,043 MB` total DB; `12×` = `935 MB` clinical / `1,425 MB` reporting / `3,109 MB` total DB.
