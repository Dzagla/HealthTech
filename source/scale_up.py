#!/usr/bin/env python3
"""
scale_up.py : grow the HealthTech clinical extract to a larger size, keeping its structure AND its mess.

Usage (run from source/, where the sample CSVs live in ./data/):
    python scale_up.py                         # default factor 4  -> ./data_scaled_4/
    python scale_up.py --factor 12             # 3x the default    -> ./data_scaled_12/
    python scale_up.py --factor 1              # sanity check: output must be byte-identical to the sample
    python scale_up.py --keep-patients         # do NOT grow the patient table (see decision 2)

Standard library only (no pandas needed). Reproducible: same --seed + --factor => identical files.
The sample CSVs in --src are never modified. load.sql's format is respected: same 8 file names, same
column order, header row, NULL = empty field, true/false booleans, ISO dates.

HOW IT WORKS
  Copy 0 is the sample, byte for byte. Copies 1..factor-1 are clones with new primary keys and shifted dates.
  Grown tables: patients, encounters, diagnoses, procedures, billing.
  Copied as they are: specialties, departments, providers (reference data, a few hundred rows).

DESIGN DECISIONS (each is a choice you should be able to defend; record them in scale_up_notes.md)
  1. Primary keys: each table's PK range is shifted by k * (its own range width), so ids stay contiguous,
     unique, and never overlap another copy.
  2. Patients grow with encounters. If they did not, visits per patient would rise from 3.4 to 13.6 (factor 4)
     and 40.9 (factor 12) and the share of encounters followed by a return within 30 days would jump from ~24%
     to 58% and 78%: the readmission question (Q3) would change character as the data grew. --keep-patients
     gives the other behaviour (useful for reproducing the brief's "forty-odd thousand patients" literally).
  3. Foreign keys to tables that are copied as they are (provider, department, specialty) are unchanged, so
     every NULL and every orphan reference reappears at exactly the sample's rate. A patient reference follows
     its cloned patient; an orphan patient or an orphan child -> encounter reference moves to a far-away id
     range, so it stays an orphan instead of accidentally pointing at a real clone.
  4. Dates: all of one patient's encounters move by the same rotation inside a copy, so the gaps between that
     patient's visits survive (readmission patterns, overlaps). The rotation wraps inside the encounter's own
     side of the system-upgrade cut-off, so "department_id is blank before the upgrade" stays exactly true.
     Diagnosis / procedure / billing dates move with their encounter, keeping their odd offsets from it.
  5. No new accidental duplicates: if a clone would land on the same (patient, provider, date) as an unrelated
     encounter, it is nudged a day. Genuine duplicates in the sample are cloned as duplicates.
  6. Everything else (spellings, codes, amounts, statuses, blanks, bad dates) is copied verbatim: the mess is
     the point.
"""
import argparse
import csv
import datetime as dt
import os
import shutil
import sys
import time
from collections import Counter

DEFAULT_FACTOR = 4
MAX_FACTOR = 200                    # keeps every id (including far-away orphan ids) inside PostgreSQL's integer
ORPHAN_STRIDE = 10_000_000          # moves orphan references far outside any valid id range

REFERENCE = ["specialties", "departments", "providers"]          # copied as they are
ENC_TABLES = ["encounters", "diagnoses", "procedures", "billing"]

# column positions (must match the CSV headers / load.sql)
PAT_ID, PAT_REG = 0, 7
ENC_ID, ENC_PAT, ENC_PROV, ENC_DEPT, ENC_ADM, ENC_DIS = 0, 1, 2, 3, 5, 6
DIAG_ID, DIAG_ENC, DIAG_DATE = 0, 1, 5
PROC_ID, PROC_ENC, PROC_DATE = 0, 1, 4
BILL_ID, BILL_ENC, BILL_DATE = 0, 1, 4

MASK = (1 << 64) - 1


def mix(x):
    """splitmix64 finaliser: a stable integer hash (Python's own hash() changes between runs)."""
    x = (x + 0x9E3779B97F4A7C15) & MASK
    x = ((x ^ (x >> 30)) * 0xBF58476D1CE4E5B9) & MASK
    x = ((x ^ (x >> 27)) * 0x94D049BB133111EB) & MASK
    return x ^ (x >> 31)


def to_int(s):
    try:
        return int(s)
    except (TypeError, ValueError):
        return None


def to_date(s):
    try:
        return dt.date.fromisoformat(s)
    except (TypeError, ValueError):
        return None


def shift_date(s, days):
    """Shift an ISO date string; anything blank or unparsable is returned untouched."""
    d = to_date(s)
    return s if d is None else (d + dt.timedelta(days=days)).isoformat()


def read_rows(path):
    with open(path, newline="", encoding="utf-8") as f:
        r = csv.reader(f)
        header = next(r)
        return header, list(r)


def stream(path):
    with open(path, newline="", encoding="utf-8") as f:
        r = csv.reader(f)
        next(r)
        yield from r


def parse_args():
    p = argparse.ArgumentParser(description="Scale the HealthTech clinical extract.")
    p.add_argument("--factor", type=int, default=DEFAULT_FACTOR, help="size multiplier vs the sample (default 4)")
    p.add_argument("--seed", type=int, default=42, help="seed: same seed + factor => identical output")
    p.add_argument("--src", default="data", help="folder with the sample CSVs")
    p.add_argument("--out", default=None, help="output folder (default data_scaled_<factor>)")
    p.add_argument("--keep-patients", action="store_true", help="do not grow the patients table")
    p.add_argument("--skip-verify", action="store_true", help="skip the self-check at the end")
    return p.parse_args()


def sample_profile(enc_rows):
    """Window, and the system-upgrade cut-off, measured from the sample (never hard-coded)."""
    adms = [a for a in (to_date(r[ENC_ADM]) for r in enc_rows) if a]
    start, end = min(adms), max(adms)
    cut = min(to_date(r[ENC_ADM]) for r in enc_rows if r[ENC_DEPT] != "" and to_date(r[ENC_ADM]))
    messy = sum(1 for r in enc_rows if to_date(r[ENC_ADM]) and (r[ENC_DEPT] != "") != (to_date(r[ENC_ADM]) >= cut))
    if messy:
        print(f"  note: {messy} encounters break the 'department_id filled from the cut-off on' rule; "
              f"they keep their side.", file=sys.stderr)
    return start, end, cut


def enc_key(pat, prov, adm_date):
    """Integer fingerprint of (patient, provider, admission date): what makes two encounters 'duplicates'."""
    return mix(((to_int(pat) or 0) * 1_000_003 + (to_int(prov) or 0)) * 1_000_003
               + (adm_date.toordinal() if adm_date else 0))


def encounter_delta(row, pat_value, k, seed, start, end, cut, owner, group):
    """Days to move this encounter by in copy k.

    The admission date rotates inside its own side of the cut-off (before / after the system upgrade), by an
    amount that depends only on the (original) patient, so one patient's visits keep their spacing. If the new
    (patient, provider, date) would coincide with an unrelated encounter, nudge by a day: scaling must not
    invent duplicate encounters. `group` = (sample duplicate-group, copy number): only rows that were genuine
    duplicates of each other in the sample, within the same copy, may still coincide."""
    adm = to_date(row[ENC_ADM])
    if adm is None:
        return 0
    dis = to_date(row[ENC_DIS])
    if adm < cut:
        lo, hi = start, cut - dt.timedelta(days=1)
    else:
        span = max((dis - adm).days, 0) if dis else 0
        lo, hi = cut, end - dt.timedelta(days=span)          # keep discharge inside the window
    length = (hi - lo).days + 1
    if length <= 0 or not (lo <= adm <= hi):
        return 0
    pid = to_int(row[ENC_PAT])
    if pid is None:                                           # no patient id: fall back to the encounter id
        pid = to_int(row[ENC_ID]) or 0
    raw = mix(mix(seed) ^ (k << 40) ^ pid) % length
    new_adm = lo + dt.timedelta(days=((adm - lo).days + raw) % length)
    for _ in range(60):
        key = enc_key(pat_value, row[ENC_PROV], new_adm)
        who = owner.get(key)
        if who is None or who == group:
            owner[key] = group
            break
        new_adm += dt.timedelta(days=1 if new_adm < hi else -1)
    return (new_adm - adm).days


def generate(args, out):
    t0 = time.time()
    src, F, seed = args.src, args.factor, args.seed
    scale_patients = not args.keep_patients
    os.makedirs(out, exist_ok=True)

    grown = (["patients"] if scale_patients else []) + ENC_TABLES
    for t in REFERENCE + ([] if scale_patients else ["patients"]):
        shutil.copyfile(os.path.join(src, f"{t}.csv"), os.path.join(out, f"{t}.csv"))

    rows = {}
    for t in grown:
        _, rows[t] = read_rows(os.path.join(src, f"{t}.csv"))
        shutil.copyfile(os.path.join(src, f"{t}.csv"), os.path.join(out, f"{t}.csv"))   # copy 0 = the sample
    if not scale_patients:
        _, rows["patients"] = read_rows(os.path.join(src, "patients.csv"))

    start, end, cut = sample_profile(rows["encounters"])
    print(f"sample window {start} .. {end}; upgrade cut-off (first filled department_id) {cut}")
    print(f"patients {'grow with encounters' if scale_patients else 'kept at sample size (--keep-patients)'}")

    def stride(t, idx):
        ids = [int(r[idx]) for r in rows[t]]
        return max(ids) - min(ids) + 1
    pat_stride = stride("patients", PAT_ID)
    enc_stride = stride("encounters", ENC_ID)
    diag_stride = stride("diagnoses", DIAG_ID)
    proc_stride = stride("procedures", PROC_ID)
    bill_stride = stride("billing", BILL_ID)
    pat_ids = {r[PAT_ID] for r in rows["patients"]}
    enc_ids = {r[ENC_ID] for r in rows["encounters"]}

    owner, groups = {}, []                       # (patient, provider, date) fingerprint -> owner token
    for r in rows["encounters"]:                 # token = (duplicate-group << 10) | copy number; sample = copy 0
        g = enc_key(r[ENC_PAT], r[ENC_PROV], to_date(r[ENC_ADM]))
        groups.append(g)
        owner.setdefault(g, g << 10)

    writers, files = {}, {}
    for t in grown:
        f = open(os.path.join(out, f"{t}.csv"), "a", newline="", encoding="utf-8")
        files[t] = f
        writers[t] = csv.writer(f, lineterminator="\n")

    for k in range(1, F):
        if scale_patients:
            w = writers["patients"]
            for r in rows["patients"]:
                n = list(r)
                n[PAT_ID] = str(int(r[PAT_ID]) + k * pat_stride)
                w.writerow(n)

        deltas = {}
        w = writers["encounters"]
        for r, g in zip(rows["encounters"], groups):
            pv = r[ENC_PAT]
            if scale_patients and to_int(pv) is not None:
                pnew = str(int(pv) + k * (pat_stride if pv in pat_ids else ORPHAN_STRIDE))
            else:
                pnew = pv
            d = encounter_delta(r, pnew, k, seed, start, end, cut, owner, (g << 10) | k)
            deltas[r[ENC_ID]] = d
            n = list(r)
            n[ENC_ID] = str(int(r[ENC_ID]) + k * enc_stride)
            n[ENC_PAT] = pnew
            n[ENC_ADM] = shift_date(r[ENC_ADM], d)
            n[ENC_DIS] = shift_date(r[ENC_DIS], d)
            w.writerow(n)

        def child(table, pk_idx, enc_idx, date_idx, pk_stride):
            w = writers[table]
            for r in rows[table]:
                n = list(r)
                n[pk_idx] = str(int(r[pk_idx]) + k * pk_stride)
                e = r[enc_idx]
                if e in enc_ids:                                   # normal child: follows its encounter
                    n[enc_idx] = str(int(e) + k * enc_stride)
                    n[date_idx] = shift_date(r[date_idx], deltas[e])
                else:                                              # orphan: stay an orphan, far from valid ids
                    ev = to_int(e)
                    if ev is not None:
                        n[enc_idx] = str(ev + k * ORPHAN_STRIDE)
                    n[date_idx] = shift_date(r[date_idx], mix(mix(seed) ^ (k << 40) ^ (ev or 0)) % 730)
                w.writerow(n)

        child("diagnoses", DIAG_ID, DIAG_ENC, DIAG_DATE, diag_stride)
        child("procedures", PROC_ID, PROC_ENC, PROC_DATE, proc_stride)
        child("billing", BILL_ID, BILL_ENC, BILL_DATE, bill_stride)
        print(f"  copy {k + 1}/{F} written ({time.time() - t0:.0f}s)")

    for f in files.values():
        f.close()
    print(f"generated in {time.time() - t0:.0f}s -> {out}/")
    return start, cut


def profile(folder, start, cut):
    """Measure the numbers that must survive scaling (streams the files: low memory even at factor 12)."""
    out = {"rows": {}}
    patients = {}
    for r in stream(os.path.join(folder, "patients.csv")):
        patients[r[PAT_ID]] = to_date(r[PAT_REG])
    out["rows"]["patients"] = len(patients)
    providers = {r[0] for r in stream(os.path.join(folder, "providers.csv"))}
    n = dept_blank = dis_blank = pat_orph = prov_orph = bad_dates = dups = boundary = pre_reg = 0
    enc_ids, seen, visits = set(), set(), Counter()
    packed = []                                   # (patient, admission, discharge) packed into one int per visit
    base = start.toordinal() - 100
    for r in stream(os.path.join(folder, "encounters.csv")):
        n += 1
        a, d = to_date(r[ENC_ADM]), to_date(r[ENC_DIS])
        dept_blank += r[ENC_DEPT] == ""
        dis_blank += r[ENC_DIS] == ""
        pat_orph += r[ENC_PAT] != "" and r[ENC_PAT] not in patients
        prov_orph += r[ENC_PROV] != "" and r[ENC_PROV] not in providers
        bad_dates += bool(a and d and d < a)
        k = enc_key(r[ENC_PAT], r[ENC_PROV], a)
        dups += k in seen
        seen.add(k)
        visits[r[ENC_PAT]] += 1
        if a:
            boundary += (r[ENC_DEPT] != "") == (a < cut)           # filled before the cut-off, or blank after it
            reg = patients.get(r[ENC_PAT])
            pre_reg += bool(reg and a < reg)
            if d and to_int(r[ENC_PAT]) is not None:
                packed.append((int(r[ENC_PAT]) << 24) | ((a.toordinal() - base) << 12) | (d.toordinal() - base))
        enc_ids.add(int(r[ENC_ID]))
    del seen
    packed.sort()
    returned = 0
    for i in range(len(packed) - 1):
        if packed[i] >> 24 == packed[i + 1] >> 24:
            gap = ((packed[i + 1] >> 12) & 4095) - (packed[i] & 4095)          # next admission - this discharge
            returned += 0 <= gap <= 30
    out["rows"]["encounters"] = n
    out["enc_dept_blank"] = dept_blank / n
    out["enc_discharge_blank"] = dis_blank / n
    out["enc_patient_orphan"] = pat_orph / n
    out["enc_provider_orphan"] = prov_orph / n
    out["enc_discharge_before_admission"] = bad_dates / n
    out["enc_duplicates"] = dups / n
    out["enc_before_patient_registered"] = pre_reg / n
    out["enc_returned_within_30d"] = returned / max(len(packed), 1)
    out["visits_per_patient"] = n / max(len(visits), 1)
    out["boundary_violations"] = boundary
    out["encounter_ids_unique"] = len(enc_ids) == n
    for t, idx in (("diagnoses", DIAG_ENC), ("procedures", PROC_ENC), ("billing", BILL_ENC)):
        m = orph = 0
        ids = set()
        for r in stream(os.path.join(folder, f"{t}.csv")):
            m += 1
            orph += r[idx] != "" and to_int(r[idx]) not in enc_ids
            ids.add(r[0])
        out["rows"][t] = m
        out[f"{t}_encounter_orphan"] = orph / m
        out[f"{t}_ids_unique"] = len(ids) == m
    return out


def verify(src, out, factor, start, cut, scale_patients):
    print("verifying (sample vs scaled)...")
    a, b = profile(src, start, cut), profile(out, start, cut)
    ok = True
    for t in ["patients"] + ENC_TABLES:
        exp = a["rows"][t] * (factor if (t != "patients" or scale_patients) else 1)
        good = b["rows"][t] == exp
        ok &= good
        print(f"  rows {t:<11} sample {a['rows'][t]:>9,}  scaled {b['rows'][t]:>10,}  expected {exp:>10,}  {'OK' if good else 'MISMATCH'}")
    for key in a:
        if key == "rows":
            continue
        va, vb = a[key], b[key]
        if isinstance(va, bool):
            good = vb is True
            ok &= good
            print(f"  {key:<34} {va}  ->  {vb}  {'OK' if good else 'FAIL'}")
        elif key == "boundary_violations":
            good = vb == 0
            ok &= good
            print(f"  {key:<34} {va}  ->  {vb}  {'OK' if good else 'FAIL'}")
        elif key == "visits_per_patient":
            good = abs(va - vb) <= 0.15 * va
            ok &= good
            print(f"  {key:<34} {va:8.2f}  ->  {vb:8.2f}  {'OK' if good else 'DRIFT'}")
        else:
            good = abs(va - vb) <= max(0.002, 0.15 * va)       # rates may drift a little, never wildly
            ok &= good
            print(f"  {key:<34} {va:8.4%}  ->  {vb:8.4%}  {'OK' if good else 'DRIFT'}")
    print("verify:", "PASSED" if ok else "FAILED")
    return ok


def main():
    args = parse_args()
    if not 1 <= args.factor <= MAX_FACTOR:
        sys.exit(f"--factor must be a whole number between 1 and {MAX_FACTOR}")
    out = args.out or f"data_scaled_{args.factor}"
    if os.path.abspath(out) == os.path.abspath(args.src):
        sys.exit("refusing to write over the sample folder")
    if os.path.exists(os.path.join(out, "encounters.csv")):
        sys.exit(f"{out}/ already has data; delete it or choose another --out (appending would double the data)")
    print(f"factor={args.factor} seed={args.seed} src={args.src} out={out}")
    start, cut = generate(args, out)
    if not args.skip_verify and not verify(args.src, out, args.factor, start, cut, not args.keep_patients):
        sys.exit(1)


if __name__ == "__main__":
    main()
