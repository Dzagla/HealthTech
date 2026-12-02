<!--
  THE HONEST ANSWER the brief demands: how much provider department history is recoverable vs lost.
  Required shape: "partially recoverable, HERE'S HOW, here's where it stops, here's my CONFIDENCE LEVEL" with EVIDENCE.
  A comfortable guess is explicitly ruled out. Marked inside the Evaluate dimension.

  Structure your evidence trail:
   1. What the source STORES: providers.department_id = CURRENT only. No history table. (cite schema.sql)
   2. Possible sources of past-department evidence in this extract:
        a. encounters.department_id: populated only AFTER the system upgrade (find the cut-off date; measure % populated before/after)
        b. procedures.provider_id + encounter department
        c. providers.hired_at (earliest possible start in current department)
        d. anything else you discover (patterns in provider/department co-occurrence)
   3. What you can reconstruct, for which period, for how many providers, with what method.
   4. What is LOST for good: e.g. a provider who moved BEFORE the upgrade and had no encounter after it that reveals the old department; a move that happened inside a gap.
   5. Test your inference: take the post-upgrade period where you DO know the truth (encounters.department_id), hide it, apply your inference method, compare. That gives you a measured accuracy number to base the confidence level on.
   6. Confidence statement per period/segment (e.g. High / Medium / Low with the accuracy % behind each). 
   7. What compliance should be told and what must be recorded going forward (the Type 2 tracking from now on).
  Use 07_provider_history/sql/recover_probe.sql for the queries.
-->

# Provider department history: how much is recoverable?

## Summary (3 lines, numbers)
## What the source stores
## Evidence available
## Reconstruction method
## Validation (hold-out test and accuracy)
## What is lost for good
## Confidence by period
| Period | Providers affected | Recoverable? | Method | Accuracy measured | Confidence |
|---|---|---|---|---|---|
## Consequence for compliance reports
