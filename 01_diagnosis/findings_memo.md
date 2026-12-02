<!--
  DELIVERABLE 1b: the findings memo. Use the programme's shared "data findings" template from Evalu8
  (its headings are what a grader marks against; align this file to them).
  Graded on: real timings, surfacing MISLEADING problems (not just obvious ones), RANKING BY RISK,
  and not wasting effort on things that were never broken.
  Every finding needs: what, how detected (name the probe/query), the number, impact on Q1-Q4, rank.
-->

# Findings memo: clinical extract diagnosis

## 1. Size and baseline (measured, not estimated)
- Row counts: (see 00_setup/row_counts.md)
- Timings of Q1-Q4 as-is at default factor and 3x: (table; median of warm runs + cold run; plans linked)

| Question | Scale factor | Cold (s) | Warm median (s) | Runs | Plan file |
|---|---|---|---|---|---|

## 2. Findings, ranked by risk (highest first)
<!-- One row per finding. "Risk" = how wrong could a leadership number be, how many rows, how silently. -->

| Rank | Finding | How detected (probe) | Count / % | Impact on which question | Verdict: fix / document / leave alone | Why |
|---|---|---|---|---|---|---|
| 1 | | | | | | |

## 3. Things that look wrong but are not (deliberate or harmless)
<!-- E.g. gaps explained by the system upgrade, legitimately empty discharge_date for outpatient, etc.
     Say why you left each alone. This scores marks. -->

## 4. The readmission definition: holes
<!-- Answer Dr Mensah directly: where does "discharge followed by a new encounter within 30 days" break? With numbers where possible. -->

## 5. Provider department history: pointer
<!-- Summary only; evidence lives in 07_provider_history/recoverability.md -->

## 6. What I could not verify
