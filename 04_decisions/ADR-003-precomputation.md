<!--
  ADR 3: WHAT YOU PRE-COMPUTED (and what you deliberately did NOT).
  Evidence-led: show the fine-grain fact table's measured timing against the latency budget FIRST. Only pre-compute
  what the measurement says you must. "Index alone met the budget so I added no summary" is a valid, rubric-rewarded answer.
  Cover: staleness allowed, what keeps it in step with the fact table, what happens on disagreement, refresh lock behaviour
  (REFRESH MATERIALIZED VIEW exclusive lock vs CONCURRENTLY + unique index), non-additive measures (rates, distinct counts).
-->

# ADR-003: Pre-computation

- Status / Date:
## Context (measured numbers)
## Decision
## Alternatives (nothing / indexes only / summary table / materialised view)
## Cost paid (size, load time, extra thing to keep in step)
## Staleness and failure behaviour
