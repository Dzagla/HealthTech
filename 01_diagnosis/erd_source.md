# Source Clinical Schema ERD (`clinical.*`)

Annotated Crow's Foot diagram exported in [erd_source.png](erd_source.png) (and included in the left half of [erd_both_layers.md](../02_reporting_layer/erd/erd_both_layers.md)).

## Foreign-key / relationship audit (`sample`, `1×`)

| Relationship line | Orphan count measured | NULL FK count | Of N child rows |
|---|---:|---:|---:|
| encounters.patient_id -> patients | 95 | 0 | 138,688 |
| encounters.provider_id -> providers | 240 | 0 | 138,688 |
| encounters.department_id -> departments | 0 | 57,434 | 138,688 |
| encounters.specialty_id -> specialties | 0 | 0 | 138,688 |
| providers.specialty_id -> specialties | 0 | 0 | 318 |
| providers.department_id -> departments | 0 | 0 | 318 |
| diagnoses.encounter_id -> encounters | 0 | 0 | 255,612 |
| procedures.encounter_id -> encounters | 0 | 0 | 126,377 |
| procedures.provider_id -> providers | 0 | 0 | 126,377 |
| billing.encounter_id -> encounters | 311 | 0 | 136,612 |

## Non-FK range, date, and domain contract checks (`clinical.*`)

Detected by [diagnosis_checks.sql](sql/diagnosis_checks.sql) and ranked in [findings_memo.md](findings_memo.md):

| Check / constraint missing in source | Measured sample count | Handling in reporting layer |
|---|---:|---|
| Negative `billing.charge_amount` (`< 0`) | 141 | Logged to `reporting.etl_reject`; preserved in `fact_billing` for 1:1 tie-out |
| `billing.paid_amount > charge_amount` | 577 | Preserved in `fact_billing` (financial adjustment/overpayment vs split unconfirmed) |
| `billing.payment_status` vs. amount contradictions | 36.78M paid on `outstanding`, 9,056 zero-paid `paid` | Excluded from revenue filters (`payment_status_raw` audit-only) |
| Exact duplicate billing rows (excl. `billing_id`) | 420 | Flagged via `fact_billing.is_exact_duplicate_suspect` |
| Inverted encounter dates (`discharge_date < admission_date`) | 180 | Excluded from eligible readmissions; quarantined in `etl_reject` |
| Open encounters (`discharge_date IS NULL`) | 565 | Mapped to `dim_date` `date_key = -1`; excluded from completed-stay denominator |
| Encounter before patient birth (`admission_date < date_of_birth`) | 139 | Quarantined in `etl_reject` |
| Diagnoses / procedures outside `[admission_date, discharge_date]` | 314 dx / 159 proc | Preserved in bridges (documented in `findings_memo.md` F-06) |
| Dotted vs. undotted `diagnoses.icd10_code` drift | 17 / 20 codes split (53,271 undotted rows) | Canonicalised in `dim_diagnosis.norm_icd10_code`; `(encounter_sk, diagnosis_sk)` deduped |
| Mixed `patients.sex` domain (10 raw tokens) | 40,520 patients | Standardised to `F` / `M` / `Unknown` in `dim_patient.sex_standard` |
