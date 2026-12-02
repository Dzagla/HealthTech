-- Evidence queries for provider department history (read-only against clinical.*).
SET search_path TO clinical, public;

-- 1. Find the upgrade cut-off: when does encounters.department_id start being populated?
--    TODO: % non-NULL by month of admission_date. Is it a clean step or gradual? State the date and your confidence in it.

-- 2. Pre-/post-upgrade volume: how many encounters (and providers) fall on each side?

-- 3. Providers observed in MORE THAN ONE department post-upgrade
--    TODO: per provider, distinct department_id on their encounters with first/last date seen in each.
--    These are the observed department changes (ground truth after the cut-off). How many? Roughly how often do moves happen?

-- 4. Does providers.department_id (current) match the provider's most recent encounter department? How often not?
--    TODO: disagreement rate = a measure of staleness/noise in either source.

-- 5. Pre-upgrade inference candidates: for providers with encounters before the cut-off, what department evidence exists? (probably none directly: say so, with counts)
--    Candidates: assume current department held since hired_at (assumption: no moves); assume first-observed department extends backwards. Quantify how many providers each assumption affects.

-- 6. HOLD-OUT VALIDATION: pretend a post-upgrade window (e.g. first 6 months after the cut-off) is unlabelled,
--    apply the backward-extension rule from the later data, and score how often it matches the real encounters.department_id.
--    TODO: accuracy = matches / total. This number is the evidence behind your confidence level.

-- 7. Moves that are invisible: providers with NO post-upgrade encounters (retired, inactive) = history unrecoverable. Count them.
