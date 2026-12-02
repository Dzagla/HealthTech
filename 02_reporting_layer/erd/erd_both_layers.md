<!--
  DELIVERABLE 2a: ONE ERD (or one diagram with two halves) spanning the SOURCE system and YOUR design.
  Marked on: matches the actual schema and your DDL, readable by a non-DBA, deliberate denormalisations
  called out. Crow's Foot. Source half = reuse 01_diagnosis/erd_source.md as-is.
  Export an image next to this file (erd_both_layers.png) and keep the Mermaid/source file too.

  Must show:
   - source tables (clinical.*), your dim_* / fact_* / bridge_* / agg_* tables, and the staging/control tables if useful
   - the arrows where data flows source -> reporting (lineage), as annotations
   - grain stated in a sentence under each fact table
   - every deliberate denormalisation (e.g. specialty name copied onto a dimension) labelled, with
     "what keeps the copies in step" and "what happens if they disagree"
-->

```mermaid
erDiagram
  %% TODO: your star schema
```

## Grain statements (one sentence each)
- fact_?: one row = 

## Deliberate denormalisations
| Where | What is copied | What keeps it in step | What happens on disagreement |
|---|---|---|---|
