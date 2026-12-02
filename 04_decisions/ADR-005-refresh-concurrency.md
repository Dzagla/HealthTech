<!--
  OPTIONAL ADR (the brief allows 3-6; this one carries LO2, the most lab-dependent objective).
  Reproduce the race: two refreshes interleaved by hand in two psql windows at Read Committed (see tests/race_condition_demo.md)
  -> duplicate or empty window. Then EVALUATE three resolutions: advisory lock / Serializable + retry on 40001 / unique key + ON CONFLICT.
  "We used a lock" is a statement; an evaluation says what it protects against, what it doesn't, what it costs, and why you chose it
  ("a missed window rather than a duplicated one, because a wrong number costs Dr Mensah more than a late one").
  Also: isolation level for report reads (Repeatable Read for multi-query reports?), lock ordering, short transactions.
-->

# ADR-005: Refresh concurrency and idempotence

- Status / Date:
## The discrepancy reproduced (what you saw)
## Resolutions evaluated
## Decision
## Consequences
