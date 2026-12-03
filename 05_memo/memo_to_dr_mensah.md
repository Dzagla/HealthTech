# Memo to Efua

**From:** Analytics Engineering  
**Date:** 2026-12-03  
**Subject:** Reporting layer ready — risks, speed results, and policy sign-off

Switch leadership reports to the new reporting area, keep all data in our relational database (do not alter the clinical system or move to MongoDB), and confirm which returns count toward next year's readmission penalty.

## What I found

1. **Billing labels contradict payments:** Bills tagged `outstanding` hold \$36.8M in payments; 9,056 zero-payment bills are tagged `paid`. Reports sum actual charges (\$265.3M) and collections (\$183.6M), keeping 311 unlinked bills (\$636k) visible.
2. **Readmission definition holes threaten penalties:** *"Any return within 30 days"* includes outpatient visits, 1,645 planned readmissions, 8,206 transfers, 747 visits after a deceased discharge, 565 open stays, and 5,812 late-August discharges missing a 30-day window; 84% of returns switch specialties.
3. **Coding splits and duplicate patients:** Inconsistent dots split 17 of 20 diagnosis codes; 431–462 duplicate patient records slightly inflate patient counts.
4. **Provider history is partially recoverable:** Before 1 July 2025, only current departments were saved—earlier moves are lost for good. From 1 July 2025, visits record true departments (29 of 318 providers moved, causing 4.5% error without tracking). Inferring earlier assignments from first post-upgrade visits scored 98% accuracy overall (80% for movers) in validation.

## What I built

| What you asked for | Status | Evidence |
|---|---|---|
| Instant meeting answers | Built (sample) | 1–8 ms warm (2–13 ms cold) vs. 292–918 ms before |
| Clinical system untouched | Enforced | Read-only 02:00 UTC nightly copy; analysts isolated |
| Provider history tracked | Built | Ongoing moves tracked; pre-July 2025 flagged inferred |
| Documented schedule | Built | Runbook, automated checks, primary and backup owners |

## What I recommend

Move leadership dashboards onto the reporting area now using closed inpatient stays (excluding planned returns, transfers, and deaths) for readmissions. Reject shortcuts on the clinical database and reject MongoDB: cross-hospital analytics rely on linking patients, visits, diagnoses, and bills in one relational database, costing seconds nightly at 02:00 UTC and two named owners.

## What I could not stand behind

- **Full-scale and 3× speed:** Only the sample extract was timed; the scaling script is missing from the bundle.
- **Moves before 1 July 2025:** Permanently unrecoverable; earlier compliance figures carry an *inferred* flag.
- **Clinical edge cases:** Why 747 visits follow a deceased discharge, whether 420 identical bills are valid split charges, and whether emergency or against-advice returns count toward penalties.
