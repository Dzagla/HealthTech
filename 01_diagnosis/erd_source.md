# Source Clinical Schema ERD (`clinical.*`)

Annotated Crow's Foot diagram exported in [erd_source.png](erd_source.png) (and included in the left half of [erd_both_layers.md](../02_reporting_layer/erd/erd_both_layers.md)).

| Relationship line | Orphan count measured | NULL FK count | Of N child rows |
|---|---|---|---|
| encounters.patient_id -> patients | 95 | 0 | 138688 |
| encounters.provider_id -> providers | 240 | 0 | 138688 |
| encounters.department_id -> departments | 0 | 57434 | 138688 |
| encounters.specialty_id -> specialties | 0 | 0 | 138688 |
| providers.specialty_id -> specialties | 0 | 0 | 318 |
| providers.department_id -> departments | 0 | 0 | 318 |
| diagnoses.encounter_id -> encounters | 0 | 0 | 255612 |
| procedures.encounter_id -> encounters | 0 | 0 | 126377 |
| procedures.provider_id -> providers | 0 | 0 | 126377 |
| billing.encounter_id -> encounters | 311 | 0 | 136612 |



