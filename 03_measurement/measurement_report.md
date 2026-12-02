<!--
  DELIVERABLE 2c: use the programme's shared "measurement report" template from Evalu8 (headings are marked).
  Rules:
   * every number carries a scale factor, N of warm runs, median, and ONE cold run
   * keep the plan, not just the time
   * run the real statement (\o /dev/null), never count(*)-wrapped, never LIMIT
   * time ALL FOUR questions at the script's DEFAULT factor AND at 3x the default
   * compare against the latency budget in the Evalu8 brief (write the number here: ____ )
   * include the "simpler alternative": indexes alone on a throwaway copy of the clinical extract (LO5). Did it meet the budget? If yes, say so honestly and defend why you still built the layer (patient-care risk, never touching clinical, history, readmission logic).
   * state what each index/aggregate cost (disk, load time)
-->

# Measurement report

Server: PostgreSQL 16.15, 1 CPU, 1 GB, shared_buffers=128MB, default settings (any change -> ADR).
Latency budget: ____
Default factor = ____ ; 3x factor = ____ ; rows at each (see 00_setup/row_counts.md)

## A. As-is (clinical schema)
| Question | Scale | Cold (ms) | Warm median (ms) | N warm | Plan |
|---|---|---|---|---|---|

## B. Reporting layer
| Question | Scale | Cold (ms) | Warm median (ms) | N warm | Plan | Within budget? |
|---|---|---|---|---|---|---|

## C. Simpler alternative: indexes alone on the clinical schema (throwaway copy only)
| Question | Indexes added | Scale | Warm median | Meets budget? |
|---|---|---|---|---|

## D. Did it hold at 3x? 
- Growth ratio of timings vs growth ratio of data; which question degrades fastest and why (plan evidence).

## E. What indexes / aggregates cost
- Size, load time delta.

## F. Caveats
- Cold-run method and its limits; anything not measured.
