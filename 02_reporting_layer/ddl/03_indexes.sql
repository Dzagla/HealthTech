-- 03: Indexes beyond primary/unique keys. Every index states which query it serves.
-- Note: equality columns first, range/grouping columns next.

-- Q1 (Busyness by month x specialty x visit_type) & Q3 (readmissions by specialty):
-- Covers month, specialty, visit_type and includes patient_sk so Q1 can scan index/heap efficiently.
CREATE INDEX IF NOT EXISTS ix_fact_enc_adm_spec_visit
    ON reporting.fact_encounter (admission_date_key, specialty_sk, visit_type_sk)
    INCLUDE (patient_sk);

-- Q3 (Readmission summary by specialty): partial index isolating only eligible inpatient index rows (~17% of table).
CREATE INDEX IF NOT EXISTS ix_fact_enc_readm_eligible
    ON reporting.fact_encounter (specialty_sk, is_readmitted_30d)
    WHERE is_eligible_readm_index;

-- Lookup/join coverage on FK columns (PostgreSQL does not auto-index FKs):
CREATE INDEX IF NOT EXISTS ix_fact_enc_provider_sk ON reporting.fact_encounter (provider_sk);
CREATE INDEX IF NOT EXISTS ix_fact_enc_patient_sk  ON reporting.fact_encounter (patient_sk);
CREATE INDEX IF NOT EXISTS ix_fact_enc_dept_sk     ON reporting.fact_encounter (department_sk);

-- As-of lookup support on SCD Type 2 dim_provider:
CREATE INDEX IF NOT EXISTS ix_dim_provider_lookup
    ON reporting.dim_provider (provider_id, valid_from, valid_to);

-- Q4 (Revenue by month x specialty): equality/grouping keys first, INCLUDE money columns for Index-Only Scans.
CREATE INDEX IF NOT EXISTS ix_fact_billing_date_spec
    ON reporting.fact_billing (billed_date_key, specialty_sk)
    INCLUDE (charge_amount, paid_amount, encounter_id);

CREATE INDEX IF NOT EXISTS ix_fact_billing_encounter_sk
    ON reporting.fact_billing (encounter_sk);

-- Q2 (Diagnosis x procedure co-occurrence across bridges): reverse indexes on dimension FKs.
CREATE INDEX IF NOT EXISTS ix_bridge_dx_diagnosis_sk
    ON reporting.bridge_encounter_diagnosis (diagnosis_sk, encounter_sk);

CREATE INDEX IF NOT EXISTS ix_bridge_proc_procedure_sk
    ON reporting.bridge_encounter_procedure (procedure_sk, encounter_sk);
