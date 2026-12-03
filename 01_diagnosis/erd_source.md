<!--
  WHAT GOES HERE (Learning Path topic 2): your Crow's Foot ERD of the 8-table clinical schema.
  Any tool (draw.io, dbdiagram, Mermaid, paper + photo). Export an image into this folder
  (erd_source.png) and/or paste Mermaid below. It goes in as-is as the first half of the combined ERD.

  Relationships have NO foreign keys in the DB: draw the ones you BELIEVE exist, then test each line
  with one query ("does every child have a parent?") and write the measured orphan count beside it.
  Keep the line even where the data violates it; put the exception in the findings memo.
  You must be able to read the diagram aloud as sentences ("one provider works in one department...").
-->

```mermaid
erDiagram
  %% TODO: entities with attributes + relationships, e.g.
  %% PATIENTS ||--o{ ENCOUNTERS : "has"
```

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



