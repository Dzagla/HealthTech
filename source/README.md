# `source/` — Read-only Clinical Bundle

This directory holds the upstream Evalu8 PostgreSQL environment and source dataset (`clinical.*`). **Rule:** never modify `clinical.*` tables or alter source clinical records; the reporting layer reads `clinical.*` strictly via read-only `SELECT` privileges (`reporting_etl`).

## Contents

| File / Folder | Purpose |
|---|---|
| `docker-compose.yml` | PostgreSQL `16` container capped at `1 CPU`, `1 GB RAM`, `128MB shared_buffers`, and default `4MB work_mem`. |
| `.env.example` | Database connection template (copy to root `.env`; never commit credentials). |
| `schema.sql` | Creates the `clinical` schema (`specialties`, `departments`, `providers`, `patients`, `encounters`, `diagnoses`, `procedures`, `billing`). |
| `load.sql` | Loads the `1×` sample extract CSVs from `data/` and runs `ANALYZE`. |
| `data/` | `1×` sample extract CSVs (`138,688` encounters; `88 MB` clinical schema). |
| `scale_up.py` | Synthesizes scaled CSV extracts (`DEFAULT_FACTOR = 4` -> `data_scaled_4/`, `TRIPLE_FACTOR = 12` -> `data_scaled_12/`; generated folders are git-ignored). |

## Reproducing `4×` and `12×` extracts

```bash
cd source
python scale_up.py              # generates data_scaled_4/  (554,752 encounters, 319 MB clinical)
python scale_up.py --factor 12  # generates data_scaled_12/ (1,664,256 encounters, 935 MB clinical)
```

Measured scale-up generation times, load durations, and database sizes are recorded in [../03_measurement/scale_up_notes.md](../03_measurement/scale_up_notes.md) and [../00_setup/row_counts.md](../00_setup/row_counts.md).
