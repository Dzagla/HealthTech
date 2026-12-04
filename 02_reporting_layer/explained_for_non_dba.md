# The four answers, plainly

## 1. How busy is each specialty?

For each month, specialty, and visit type (outpatient, inpatient, or emergency), this report counts total visits and unique patients seen. Because one patient can visit several times across different months or specialties, unique patient counts apply only to each single row and cannot be added up across months to get a yearly total. In the live clinical system, answering this requires scanning and sorting every visit on disk each time someone opens the dashboard—taking **2.1 seconds** at production-like size (555k visits) and **6.4 seconds** at 3× future growth (1.66M visits). In the reporting layer, those monthly totals are calculated once overnight and stored in a small 864-row summary table, so the report now returns in **2.8 ms** (`4×`) and **2.6 ms** (`12×`)—nearly **2,500× faster** at 3× scale, without touching the clinical system. Note also that roughly 431–462 duplicate patient registrations exist in the sample records, which slightly inflates unique patient counts by about 1%.

| Month | Specialty | Visit type | Visits | Unique patients |
|---|---|---|---:|---:|
| 2024-09-01 | Cardiology | emergency | 74 | 74 |
| 2024-09-01 | Cardiology | inpatient | 85 | 85 |
| 2024-09-01 | Cardiology | outpatient | 208 | 207 |
| 2024-09-01 | Emergency Medicine | emergency | 106 | 106 |
| 2024-09-01 | Emergency Medicine | inpatient | 89 | 89 |
| 2024-09-01 | Emergency Medicine | outpatient | 301 | 296 |

## 2. What conditions and treatments go together?

This report counts how many distinct hospital visits recorded both a given condition (diagnosis code) and a given procedure together. Showing up in the same visit means they occurred together—not that one caused the other—and each visit is counted at most once per pair even if a code was entered twice. Before cleanup, 17 of the 20 diagnosis codes were typed both with and without dots (for example, `C50.911` and `C50911`), which split the same condition across separate rows, and joining diagnoses to procedures on the fly forced the clinical database to sort millions of combinations—taking **6.4 seconds** at `4×` and **20.6 seconds** at `12×` (3× growth). The reporting layer standardises every code during the nightly refresh and stores the 300 distinct pairs ready to read, cutting query time to **1.7 ms** (`4×`) and **1.5 ms** (`12×`)—nearly **14,000× faster** at 3× scale.

| Condition | Treatment | Visits where both occurred |
|---|---|---:|
| `C50911` — Malignant neoplasm of right female breast | `96413` — Chemotherapy infusion | 1,619 |
| `N390` — Urinary tract infection | `99213` — Established outpatient visit | 897 |
| `I10` — Essential hypertension | `99213` — Established outpatient visit | 863 |
| `I509` — Heart failure, unspecified | `27130` — Total hip arthroplasty | 843 |
| `J449` — COPD, unspecified | `99213` — Established outpatient visit | 840 |
| `B509` — Plasmodium falciparum malaria | `59400` — Routine obstetric care | 839 |

## 3. Which specialties keep readmitting patients? (and where the "30 day" rule is shaky)

This report shows each specialty's 30-day readmission rate alongside both numbers behind the percentage: eligible hospital discharges (the denominator) and returns within 30 days (the numerator), because percentages cannot be averaged directly across specialties. Measuring *"a discharge followed by a new visit within 30 days"* blindly across all visits produces misleading numbers (**23.74%** at `4×` / **23.58%** at `12×` across all visits, vs. **26.54%** at `4×` / **25.96%** at `12×` for adjusted eligible inpatient stays): the naive rule sweeps in routine outpatient follow-ups, 1,645 planned readmissions, 8,206 inter-hospital transfers, 747 visits recorded *after* a patient was marked deceased, 565 still-open visits with no discharge date, 180 inverted discharge dates, and 5,812 recent August 2026 discharges in the sample extract without a full 30-day follow-up window (84.3% of returns also go to a different specialty). On the raw system, scanning patient timelines took **1.6 seconds** (`4×`) and **3.8 seconds** (`12×`). Because the reporting layer pre-flags eligible inpatient stays during the nightly load and keeps a tiny fast-lookup list, the specialty table loads in **31.5 ms** (`4×`) and **87.2 ms** (`12×` warm median; `119.2 ms` cold)—about **43× faster**.

| Specialty | Eligible inpatient discharges | Returned within 30 days | 30-day readmission rate |
|---|---:|---:|---:|
| Pulmonology | 2,082 | 635 | 30.50% |
| Orthopaedics | 1,890 | 573 | 30.32% |
| General Surgery | 1,334 | 395 | 29.61% |
| Emergency Medicine | 2,019 | 594 | 29.42% |
| Nephrology | 2,094 | 615 | 29.37% |
| General Medicine | 2,896 | 848 | 29.28% |

## 4. Where does the money come from?

This report tracks monthly billed charges (`charge_amount`) and actual money collected (`paid_amount`) by specialty. It never uses the source system's `payment_status` label (`paid`, `outstanding`, `written_off`), because our audit proved those labels contradict the numeric payment columns—for instance, nearly `36.8M` in real payments sit on bills still tagged `outstanding`, and 9,056 zero-payment rows are tagged `paid` (sample extract; the database stores currency-less numbers, while `NHIS` payer labels and Ghanaian hospital names point to Ghana cedis, unverified). It also separates billing lines from diagnosis and procedure lists so amounts are never counted twice, and keeps unlinked bills (`636k` sample / `~7.0M` at 3×) visible under `Unknown` so the layer reconciles exactly with clinical billing. On the raw system, joining and sorting bills took **2.3 seconds** (`4×`) and **7.0 seconds** (`12×`); reading the nightly 312-row monthly summary drops this to **1.4 ms** (`4×`) and **2.1 ms** (`12×`)—over **3,200× faster** at 3× scale.

| Month | Specialty | Bills | Visits | Billed charges (currency unverified) | Collected payments (currency unverified) |
|---|---|---:|---:|---:|---:|
| 2024-09-01 | Oncology | 643 | 641 | 1,274,899.90 | 853,347.72 |
| 2024-09-01 | General Medicine | 616 | 615 | 1,235,684.61 | 873,721.94 |
| 2024-09-01 | Paediatrics | 523 | 522 | 1,113,993.06 | 822,227.48 |
| 2024-09-01 | Pulmonology | 505 | 504 | 1,009,850.32 | 624,953.81 |
| 2024-09-01 | Psychiatry | 465 | 465 | 884,122.03 | 595,730.21 |
| 2024-09-01 | Emergency Medicine | 496 | 495 | 882,295.31 | 632,833.55 |
