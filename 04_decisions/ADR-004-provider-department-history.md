<!--
  ADR 4: HOW YOU TRACK PROVIDER DEPARTMENT HISTORY. Compliance requirement: past reports must show where the provider WAS.
  Cover: why SCD Type 2 (not Type 1 / Type 0), columns, the partial unique index, as-of lookup at fact load time, versioning
  detection resolution (only at refresh time), initial-load valid_from choice, no-gap/no-overlap convention, idempotence.
  Also: the effect on dimension size and join cost; whether the fact stores provider_sk or both sk and a department_sk captured on the encounter.
  Link to the evidence for how much past history is recoverable: 07_provider_history/recoverability.md (do not repeat; summarise).
-->

# ADR-004: Provider department history

- Status / Date:
## Context
## Decision
## Alternatives (Type 1 / Type 0 / snapshot table / audit log) and why they lost
## Recoverability summary (recovered / inferred / lost, with confidence)
## Consequences
