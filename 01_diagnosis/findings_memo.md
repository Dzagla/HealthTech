<!--
  DELIVERABLE 1b: the findings memo. Aligned to the shared "Data findings" headings in templates.md.
  Every finding includes: what it is, how detected, scale/count, effect on Q1-Q4, verdict, and residual risk.
-->

# Data findings — HealthTech Analytics

## Summary

Audit of the `clinical` schema sample extract (`88MB` on PostgreSQL `16.16`, `shared_buffers = 128MB`, `138,688` encounters across `2024-09-01` to `2026-08-31`; full table counts in [row_counts.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/00_setup/row_counts.md)) via [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql) and [recover_probe.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/07_provider_history/sql/recover_probe.sql) shows the source data is **not safe to query as-is**:

1. **Q4 revenue cannot trust `billing.payment_status`:** `payment_status` contradicts `paid_amount` and `charge_amount` across all four statuses (`$36.78M` paid on `'outstanding'` rows; `$36.98M` paid on `'written_off'` rows; `9,056` zero-paid rows marked `'paid'`), and `311` orphan billing rows (`$636,177.56` charged) drop out of inner joins.
2. **Q3's naive 30-day readmission definition has critical holes:** Counting any encounter within 0–30 days of a prior `discharge_date` yields `33,463` returns across all visit types vs. `8,719` from inpatient index stays—and sweeps in `747` returns *after* `'expired'` discharges, `1,645` planned readmissions, `1,439` overlapping encounters, `1,451` same-day returns, `565` unclosed encounters (`discharge_date IS NULL`), `180` inverted dates (`discharge_date < admission_date`), `5,812` right-censored discharges (`>= 2026-08-01`), plus `84.3%` (`28,201 / 33,463`) cross-specialty returns where index vs. readmitting attribution changes every specialty's rate.
3. **Q2 co-occurrence splits on ICD-10 formatting:** `17` of `20` diagnoses appear both dotted and undotted (`37` raw codes collapse to `20` normalised codes; `53,271` rows undotted).
4. **Provider department history is partially recoverable:** `encounters.department_id` switches cleanly from `0%` populated (`57,434` rows before `2025-07-01`) to `100%` (`81,254` rows from `2025-07-01`), while `providers.department_id` holds current department only (`4.50%` disagreement with post-upgrade encounters; `29` of `318` providers moved post-upgrade). Full evidence lives in [recoverability.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/07_provider_history/recoverability.md).
5. **Baseline as-is timings (`sample` `1×`, `default` `4×`, and `3×` `12×` via [measure.sh](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/measure.sh), 1 cold + 5 warm runs, `\o /dev/null` + `\timing on`):** Even on the `88MB` sample extract (`1` CPU / `1GB` RAM / `128MB` `shared_buffers`), all four queries already perform full `Seq Scan`s and spill to temp disk—and at `12×` (`1.66M` encounters, `935 MB` clinical), `q2_asis` degrades to **`20.64 s`** warm (`298 MB` sort spill across 3 workers):

| Question | Scale | Cold (ms) | Warm median (ms) | Runs | Plan & bottleneck |
|---|---|---:|---:|---:|---|
| [Q1 Busyness](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q1_busyness_asis.sql) | `1×` (`sample`) | 438.171 | 323.694 | 5 | [q1_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q1_asis_sfsample.txt) (`Seq Scan`, `external merge Disk: 5968kB`) |
| [Q1 Busyness](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q1_busyness_asis.sql) | `4×` (`default`) | 1802.154 | 1932.627 | 5 | [q1_asis_sf4.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q1_asis_sf4.txt) |
| [Q1 Busyness](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q1_busyness_asis.sql) | `12×` (`3×`) | 5851.574 | 5764.208 | 5 | [q1_asis_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q1_asis_sf12.txt) |
| [Q2 Dx–Proc pairs](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q2_dx_proc_pairs_asis.sql) | `1×` (`sample`) | 1228.004 | 917.973 | 5 | [q2_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_asis_sfsample.txt) (`external merge Disk: 13184kB + 11664kB`) |
| [Q2 Dx–Proc pairs](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q2_dx_proc_pairs_asis.sql) | `4×` (`default`) | 5511.562 | 6185.611 | 5 | [q2_asis_sf4.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_asis_sf4.txt) |
| [Q2 Dx–Proc pairs](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q2_dx_proc_pairs_asis.sql) | `12×` (`3×`) | 19290.172 | 20639.978 | 5 | [q2_asis_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q2_asis_sf12.txt) (`Batches: 32`, `298 MB` sort spill) |
| [Q3 Readmissions](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q3_readmissions_asis.sql) | `1×` (`sample`) | 250.944 | 292.050 | 5 | [q3_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_asis_sfsample.txt) (2× `Seq Scan`, `external sort Disk: 7184kB`) |
| [Q3 Readmissions](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q3_readmissions_asis.sql) | `4×` (`default`) | 1631.262 | 1241.072 | 5 | [q3_asis_sf4.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_asis_sf4.txt) |
| [Q3 Readmissions](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q3_readmissions_asis.sql) | `12×` (`3×`) | 3598.528 | 3337.859 | 5 | [q3_asis_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q3_asis_sf12.txt) |
| [Q4 Revenue](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q4_revenue_asis.sql) | `1×` (`sample`) | 476.508 | 370.466 | 5 | [q4_asis_sfsample.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q4_asis_sfsample.txt) (`Batches: 2` hash spill, `external merge Disk: 6248kB`) |
| [Q4 Revenue](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q4_revenue_asis.sql) | `4×` (`default`) | 1950.991 | 2067.586 | 5 | [q4_asis_sf4.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q4_asis_sf4.txt) |
| [Q4 Revenue](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/q4_revenue_asis.sql) | `12×` (`3×`) | 6063.518 | 6046.234 | 5 | [q4_asis_sf12.txt](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/plans/q4_asis_sf12.txt) |

*(Raw run logs recorded in [timings.csv](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/03_measurement/results/timings.csv). Cold runs restart `source-db-1`, clearing `shared_buffers`, though host/OS page cache remains warm.)*

## Reconciliation

| Stage | Rows | Delta | Reason |
|---|---:|---:|---|
| `patients` raw | 40,520 | 0 | Baseline extract ([row_counts.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/00_setup/row_counts.md)) |
| `patients` deduplicated on `(name, dob, sex)` | 40,089 | -431 | Duplicate patient rows (463 extra rows if ignoring `sex` drift) |
| `encounters` raw (`2024-09-01`..`2026-08-31`) | 138,688 | 0 | Baseline extract |
| `encounters` with valid `patient_id` | 138,593 | -95 | Orphan `patient_id`s missing from `patients` |
| `encounters` with valid `provider_id` | 138,448 | -240 | Orphan `provider_id`s missing from `providers` |
| `encounters` pre-upgrade (`< 2025-07-01`) | 57,434 | -57,434 | `department_id IS NULL` (pre-upgrade window) |
| `encounters` post-upgrade (`>= 2025-07-01`) | 81,254 | 0 | `department_id` 100.00% populated |
| `encounters` closed with valid dates | 137,943 | -745 | 565 `discharge_date IS NULL` + 180 `discharge_date < admission_date` |
| `diagnoses` raw vs. normalised codes | 255,612 | 0 | 37 raw `icd10_code`s collapse to 20 normalised codes; 2,100 duplicate `(encounter_id, icd10_code)` rows |
| `procedures` raw | 126,377 | 0 | 0 orphans, 0 duplicate `(encounter_id, cpt_code, performed_at)` rows |
| `billing` raw | 136,612 | 0 | `$265,274,207.01` charged, `$183,612,932.65` paid |
| `billing` matching `encounters` | 136,301 | -311 | 311 orphan `billing` rows (`$636,177.56` charged, `$0.00` paid) |

## Findings, ranked by risk

### F-01: `billing.payment_status` contradicts `paid_amount` / `charge_amount`, plus orphan/duplicate bills — Severity: High

- **What it is:** `billing.payment_status` (`paid`, `partially_paid`, `outstanding`, `written_off`) is inconsistent with the actual dollar columns on thousands of rows; additionally, `311` billing rows have no matching `encounter_id`, `420` rows are exact duplicates (excluding `billing_id`), `141` rows have negative `charge_amount`, and `577` rows have `paid_amount > charge_amount`.
- **How I detected it:** Sections A, B3, G1, and G2 in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql).
- **Scale:** Across `136,612` billing rows (`$265,274,207.01` charged; `$183,612,932.65` paid): `'paid'` (`54,113` rows) includes `9,056` rows with `paid_amount = 0` and `27,209` partial payments; `'outstanding'` (`27,444` rows) includes `9,004` fully paid and `13,546` partially paid rows (`$36,782,812.60` paid); `'written_off'` (`27,108` rows) includes `8,923` fully paid and `13,599` partially paid rows (`$36,975,250.27` paid). `311` orphan bills account for `$636,177.56` charged (`$0.00` paid).
- **Effect on the client's number:** Breaks **Q4 (Revenue)**. Filtering by `payment_status = 'paid'` omits `~$73.76M` in collected payments (`'outstanding'` + `'written_off'` + `'partially_paid'` actual collections) while counting `9,056` unpaid bills as paid; inner-joining `billing` to `encounters` silently drops `$636,177.56` in charges; exact duplicate rows (`420`) risk double-counting revenue.
- **What I did about it:** Documented for the reporting layer design: compute Q4 collected/billed metrics directly from `paid_amount` and `charge_amount` (never filter revenue by `payment_status`), preserve orphan billing rows via `LEFT JOIN` / `'Unknown'` encounter bucket so `$265.27M` reconciles, and decide/flag exact-duplicate billing handling in an ADR.
- **Residual risk:** Without source billing-system logs, we cannot confirm whether the `420` exact-duplicate rows and `577` overpayments are split/adjustment transactions or ETL double-loads.

### F-02: Naive 30-day readmission definition and date/disposition holes — Severity: High

- **What it is:** Dr. Mensah's working definition (*"a discharge followed by a new encounter for the same patient within 30 days"*) breaks on encounter type scope, discharge disposition, open/inverted dates, day-level granularity, right-censoring, and specialty attribution.
- **How I detected it:** Sections C2, D1, and E1 in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql) plus a `LEAD()` sequence probe across `clinical.encounters` ordered by `(admission_date, encounter_id)`.
- **Scale:** Out of `138,688` encounters: `33,463` encounters have a subsequent encounter within `0..30` days (`8,719` when restricted to `visit_type = 'inpatient'` index discharges). Specific holes measured:
  - `747` returns occur within `0..30` days **after** `discharge_disposition = 'expired'` (`2,690` expired rows total).
  - `1,645` returns occur within `0..30` days after `'planned_readmission'` (`4,961` planned rows total).
  - `8,206` discharges are `'transferred'` and `5,264` are `'against_advice'` (transfers immediately generate a new encounter).
  - `1,439` subsequent encounters overlap (`next_admission_date < discharge_date`) and `1,451` occur on the same day (`next_admission_date = discharge_date`, with no timestamp to order same-day events).
  - `565` encounters have `discharge_date IS NULL` (`450` inpatient, `115` emergency); `180` have `discharge_date < admission_date`.
  - `5,812` discharges fall in the final 30 days (`>= 2026-08-01`), so 30-day follow-up is right-censored.
  - `28,201` of `33,463` returns (`84.3%`) involve a different `specialty_id` on the next encounter (index vs. readmitting specialty blame diverges sharply).
- **Effect on the client's number:** Directly distorts **Q3 (Readmission rates)**—a naive query overstates/misallocates readmissions by including outpatient follow-ups, planned readmissions, transfers, post-expired artifacts, and right-censored denominators (with direct financial penalty risk).
- **What I did about it:** Documented every hole with exact counts for Dr. Mensah and specified explicit denominator/numerator rules to lock down in the reporting layer (inpatient index stays, excluding `'expired'`, `'planned_readmission'`, `'transferred'`, invalid/open dates, and right-censored end-window discharges, and explicitly attributing to index specialty while surfacing cross-specialty returns).
- **Residual risk:** Clinical policy confirmation is needed on whether emergency-to-inpatient and AMA (`'against_advice'`) returns belong in the penalty numerator, and why `747` encounters follow `'expired'` discharges.

### F-03: Hand-entered ICD-10 dot-notation coding drift and duplicate diagnosis rows — Severity: High

- **What it is:** `diagnoses.icd10_code` mixes dotted (`C50.911`, `E11.9`) and undotted (`C50911`, `E119`) formats for the same conditions, and `diagnoses` contains duplicate `(encounter_id, icd10_code)` rows as well as multiple `is_primary = true` flags per encounter.
- **How I detected it:** Sections B3 and D3 in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql).
- **Scale:** `255,612` diagnosis rows: `37` raw distinct codes collapse to `20` normalised codes (`17` of `20` codes appear in both forms; `202,341` rows dotted vs. `53,271` rows undotted = `20.8%`). `2,100` duplicate `(encounter_id, icd10_code)` rows exist, and `1,515` encounters have `2+` primary diagnoses (`134,367` have `1`).
- **Effect on the client's number:** Corrupts **Q2 (Diagnosis–procedure combinations)** by splitting identical diagnoses into separate ranking buckets (dotted vs. undotted), while joining `diagnoses -> encounters <- procedures` without `COUNT(DISTINCT encounter_id)` and code normalisation multiplies pair counts across duplicate diagnosis rows.
- **What I did about it:** Planned canonical code normalisation (`UPPER(REPLACE(BTRIM(icd10_code), '.', ''))`) and `COUNT(DISTINCT encounter_id)` bridge grain in the reporting layer (see `ADR-002`).
- **Residual risk:** If Q2 should restrict to primary diagnoses (`is_primary = true`), the `1,515` encounters with multiple primary flags require a deterministic tie-break or explicit multi-primary rule.

### F-04: Overwritten provider department history and pre-upgrade `NULL`s — Severity: High

- **What it is:** `providers.department_id` stores only the provider's current department (`0%` historical tracking), while `encounters.department_id` was added in a system upgrade and is `NULL` for the first 10 months of the extract.
- **How I detected it:** Sections A, C1, and H in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql) and full hold-out analysis in [recover_probe.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/07_provider_history/sql/recover_probe.sql).
- **Scale:**
  - `encounters.department_id` has a clean step cut-off on **`2025-07-01`**: `0.00%` populated (`57,434` rows) in `2024-09-01`–`2025-06-30`, and `100.00%` (`81,254` rows) in `2025-07-01`–`2026-08-31`.
  - Post-upgrade, `29` of `318` valid providers (`9.12%`) worked in more than one department (`7,387` encounters), and `3,649 / 81,106` (`4.50%`) valid post-upgrade encounters differ from `providers.department_id`.
  - Hold-out validation (`2025-07-01`–`2025-12-31` hidden, `34,811` encounters): extending `providers.department_id` backwards is `92.69%` accurate overall (`19.72%` for movers); extending first-observed post-upgrade department backwards is `98.19%` accurate overall (`80.15%` for movers). `28` providers (`5,134` pre-upgrade encounters) have a different first-observed post-upgrade department than `providers.department_id`.
- **Effect on the client's number:** Any historical department reporting using `providers.department_id` misattributes `4.50%` of post-upgrade encounters and fails to distinguish pre-upgrade transfers (Compliance Constraint 4).
- **What I did about it:** Documented the exact cut-off, recovery limits, and confidence levels in [recoverability.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/07_provider_history/recoverability.md) (pointer here); reporting layer will implement SCD Type 2 on `dim_provider` from the reporting start date and record `encounters.department_id` directly post-upgrade.
- **Residual risk:** Pre-`2025-07-01` transfers (including moves completed before `2025-07-01` or round-trips) are permanently unrecoverable from source tables (`0` pre-upgrade department evidence, `12` inactive providers, all `318` hired between `2013-09-25` and `2024-07-29`).

### F-05: Duplicate patient records and `patients.sex` coding drift — Severity: Medium

- **What it is:** The same real-world patient appears under multiple `patient_id`s, and `patients.sex` uses 10 inconsistent representations.
- **How I detected it:** Sections B1, C3, and D1 in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql).
- **Scale:** Out of `40,520` patients: `431` duplicate groups (`431` extra rows, `1.06%`) match on `(first_name, last_name, date_of_birth, sex)`, rising to `462` groups (`463` extra rows) when ignoring `sex`. `patients.sex` is split across `'F'` (`6,713`), `'M'` (`6,557`), `'f'` (`3,511`), `'m'` (`3,467`), `'Female'` (`3,431`), `'U'` (`3,403`), `'1'` (`3,375`), `<NULL>` (`3,372`), `'Male'` (`3,354`), and `'2'` (`3,337`).
- **Effect on the client's number:** Overstates **Q1 (`COUNT(DISTINCT patient_id)`)** by `~1.1%` and undercounts **Q3 (Readmissions)** whenever a returning patient is registered under a second `patient_id`.
- **What I did about it:** Documented for dimension cleaning: standardise `sex` (`F`/`M`/`Unknown`) in `dim_patient` and surface duplicate patient impact in caveats (avoid aggressive irreversible merges without an authoritative MPI key, or document probabilistic/deterministic grouping).
- **Residual risk:** Without a national ID/MRN, two distinct individuals sharing `(first_name, last_name, date_of_birth)` cannot be separated with 100% certainty.

### F-06: Unenforced foreign keys (orphan encounters) and date/duplicate anomalies — Severity: Medium

- **What it is:** Zero declared FKs allow encounters pointing to nonexistent `provider_id` or `patient_id`, plus impossible birth-date ordering and duplicate encounter rows.
- **How I detected it:** Sections A, B3, and E1 in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql) and [erd_source.md](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/erd_source.md).
- **Scale:** `240` encounters (`0.173%`) have orphan `provider_id`s (`140` distinct invalid IDs post-upgrade); `95` encounters (`0.068%`) have orphan `patient_id`s; `266` duplicate `(patient_id, provider_id, admission_date)` groups (`1,068` same-patient same-day groups); `139` encounters have `admission_date < patient.date_of_birth`; `314` diagnoses and `159` procedures have dates outside `[admission_date, discharge_date]`.
- **Effect on the client's number:** Inner joins on `patients` or `providers` silently drop up to `240` encounters across **Q1, Q3, and Q4**.
- **What I did about it:** Use `LEFT JOIN` to `'Unknown'` dimension members in the reporting layer so all clinical encounters remain accounted for and reconcilable.
- **Residual risk:** Orphan encounters missing `provider_id` still carry `encounters.specialty_id` and can be attributed at specialty level, but cannot participate in provider-level history.

### F-07: `encounters.specialty_id` disagrees with `providers.specialty_id` — Severity: Low-Medium

- **What it is:** The denormalised front-end `encounters.specialty_id` differs from the assigned provider's `providers.specialty_id` on ~1% of encounters.
- **How I detected it:** Section F in [diagnosis_checks.sql](file:///c:/Users/DonatusZagla/Desktop/NSS/DE04/Lab/01_diagnosis/sql/diagnosis_checks.sql).
- **Scale:** `1,397` mismatches across `138,448` joined encounters (`1.01%`: `0.99%` outpatient, `1.11%` inpatient, `0.96%` emergency).
- **Effect on the client's number:** Shifts `~1%` of volume, readmissions, and revenue between specialties across **Q1, Q3, and Q4** depending on which column is used.
- **What I did about it:** Documented the trade-off: `encounters.specialty_id` represents encounter-level care specialty (and works even for the `240` orphan-provider encounters), whereas `providers.specialty_id` reflects current provider credential; pick one standard consistently across Q1–Q4 (preferring `encounters.specialty_id` for encounter-time specialty, with `providers.specialty_id` mismatch noted).
- **Residual risk:** Without front-end audit logs, we cannot separate genuine cross-specialty consultations from front-end data entry errors.

## Looked wrong, is not wrong

| Apparent problem | Why it looks wrong | Why it is actually fine |
|---|---|---|
| `encounters.department_id` is `NULL` on 57,434 rows (`41.4%`) | Nearly half the encounter table is missing a foreign key | Clean step cut-off on `2025-07-01` (`0.00%` before, `100.00%` from `2025-07-01`) caused by the documented system upgrade; do not impute fake IDs—label as Pre-upgrade/Unknown |
| `encounters.discharge_date` is `NULL` on 115 emergency visits | Missing discharge dates on emergency visits | All 115 fall in `2026-08-09`–`2026-08-31` right at the end of the extract window (`2026-08-31`), representing encounters still open at extract time (unlike older open inpatient stays); exclude open visits from completed discharges |
| Multiple `billing` rows per encounter (`421` encounters have 2 rows) | Looks like duplicate billing records | Split/multi-payer or supplemental billing per encounter is normal clinical billing behaviour; do not collapse by `encounter_id` (only the `420` exact row duplicates warrant caution) |
| `providers.npi` (318/318 unique), `procedures.cpt_code` (15 clean 5-digit codes), `departments.hospital_name` | Schema lacks `UNIQUE` / `CHECK` / normalisation constraints | Measured 0 duplicate/blank NPIs, 0 CPT drift or description mismatches, and 0 `hospital_id -> hospital_name` contradictions; leave alone |
| `admission_date` vs `registered_at`, `hired_at`, `billed_at`, and future dates | Schema lacks `CHECK` constraints on date ordering | Measured `0` future dates, `0` admissions before `registered_at` or `hired_at`, and `0` `billed_at < admission_date`; no cleanup needed |

## Could not verify

- **Pre-`2025-07-01` provider department moves:** No pre-upgrade department log or audit table exists (`0` direct evidence across `57,434` pre-upgrade encounters and `52,244` pre-upgrade procedures in the sample extract).
- **Root cause of specific clinical anomalies:** Whether the `747` post-`'expired'` encounters represent misclassified `discharge_disposition`, post-mortem billing/admin encounters, or corrupted dates; whether the `420` exact-duplicate billing rows are double-loads or valid split charges; and whether the `1,397` `encounters.specialty_id` mismatches are cross-specialty consults or UI errors.
