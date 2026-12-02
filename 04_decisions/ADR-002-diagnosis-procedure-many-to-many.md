<!--
  ADR 2: HOW YOU HANDLED diagnosis <-> procedure (both many-to-many with encounter).
  Must show you understand the double-counting trap: join fact x bridge and each fact row repeats per member; sum(money) multiplies.
  Two bridges at once is worse (cross product). Evaluate the "three ways out": (1) filter via EXISTS, don't join into totals,
  (2) weighted bridge (weights are a BUSINESS decision, who agreed them?), (3) count combinations (no allocation needed).
  Include a tiny worked example with real numbers from your data showing the wrong answer and the right one.
  State how Q2 and Q4 stay correct side by side.
-->

# ADR-002: Diagnosis-procedure many-to-many

- Status / Date:
## Context
## Decision
## Alternatives considered (primary diagnosis only; finer grain; bridge unweighted; bridge weighted; pair fact)
## How double counting is prevented (with proof query)
## Consequences (what a user could still get wrong, how columns are labelled)
