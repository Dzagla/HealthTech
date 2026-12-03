<!--
  WHAT GOES HERE: instructions for where the Evalu8 bundle files go. This folder is the READ-ONLY
  source side. You never modify the clinical schema or its data (brief constraint).
-->

# source/ : the Evalu8 bundle (do not edit)

Drop these files here from Evalu8:

- `docker-compose.yml`  (PostgreSQL 16, 1 CPU, 1 GB, default settings. Do NOT raise limits to make a query pass. Any setting change needs an ADR.)
- `load.sql`
- `scale_up.py`  (read it: find the default factor, record it in `.env`)
- `README.md` from the bundle (rename to `BUNDLE_README.md` to avoid clashing with this file)
- the CSVs (`patients.csv`, `providers.csv`, ...)
- `.env.example` from the bundle (compare with the root one)

`schema.sql` is already here (reproduced from the lab materials).

## Scaled data (block 11: waiting, not work)
```bash
pip install pandas
python source/scale_up.py --help        # find the factor argument and default
# generate default factor into source/data_scaled_default/ and 3x into source/data_scaled_3x/
# then load each into a FRESH database copy, one at a time, and run your measurements.
```
Record generation + load wall-clock times in `03_measurement/scale_up_notes.md`.
Start this overnight or at lunch. Do it before block 12.
