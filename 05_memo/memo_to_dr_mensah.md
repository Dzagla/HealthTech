# Memo to Efua

**From:** Analytics Engineering  
**Date:** 2026-12-04  
**Subject:** Reporting layer ready — penalty risks, costs, speed, and sign-off

Move leadership dashboards onto our new relational reporting area (keep clinical tables intact, reject MongoDB) and confirm which hospital returns count toward next year's readmission penalty.

## What I found

1. **Readmission rules carry penalty risk:** Counting any 30-day return reports **23.74%** at production scale (23.58% at 3×), versus **26.54%** (25.96% at 3×) for eligible stays. Filtering out clinic visits, 1,645 planned stays, 8,206 transfers, 747 post-death records, 565 open stays, and 5,812 August 2026 discharges shrinks the denominator (eligible discharges) faster than returns, raising the rate; 84% also switch specialties.
2. **Billing labels contradict payments:** Bills tagged *outstanding* hold 36.8M paid; 9,056 zero-payment bills say *paid*. Reports sum charges (265.3M) and collections (183.6M), keeping 311 unlinked bills (636k) visible. Numbers lack currency labels; NHIS claims and Ghanaian hospitals point to cedis (GHS), unconfirmed.
3. **Coding splits and duplicates:** Inconsistent dots split 17 of 20 diagnoses; 431–462 duplicate patients slightly inflate counts.
4. **Provider history (29 movers):** Pre-July 2025 transfers are lost. Since July 2025, 29 of 318 doctors moved. Extending post-upgrade departments backward scored 98.2% overall (vs. 92.7% naive) and 80.2% across those 29 movers (vs. 19.7%).

## What I built

| Goal | Status | Evidence |
|---|---|---|
| Fast meeting answers | Tested (4×, 12×) | 1.4–31.5 ms (555k visits), 1.5–87.2 ms (1.66M visits, 119 ms cold) vs. 1.6–20.6 s |
| Clinical safety | Enforced | Live tables untouched; 02:00 UTC copy (~2 min now, 6.6 min at 3×) shares one processor |
| Provider history | Built | Post-July moves saved; pre-July records flagged inferred |
| Storage & freshness | Documented | Adds 473 MB (4× vs. 319 MB) / 1,425 MB (12× vs. 935 MB); 24h max lag |

## What I recommend

Switch executive reports now using eligible closed stays for readmissions. Stay relational: MongoDB fails cross-hospital reporting, and shortcuts failed testing (4.6–24.3 s at 3×). Assign primary and backup staff to the runbook owner slots.

## What I could not stand behind

- **Pre-July 2025 moves:** Unrecoverable; older shares extrapolate 6 months across 10 blind months (*inferred*).
- **Clinical & load gaps:** Why 747 visits follow deceased discharges, whether 420 twin bills are splits, confirmed currency (GHS), overnight contention during 6.6-minute refreshes, and emergency or against-advice penalty rules.
