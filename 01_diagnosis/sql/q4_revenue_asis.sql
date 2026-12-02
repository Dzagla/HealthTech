-- Q4 AS-IS: Where does the money come from? Revenue by specialty by month, from billing.
--
-- TODO (you write it). Decisions to make and document:
--   * "Revenue": charge_amount (billed) vs paid_amount (collected)? Pick, label, maybe show both.
--   * Month: encounter admission month vs billing.billed_at month? They differ. Which does leadership mean?
--   * Specialty path: billing -> encounters -> specialty (which specialty column?).
--   * Duplicated billing rows per encounter? Multiple bills per encounter is legitimate (not necessarily a fault).
--   * NULL / negative / zero amounts, paid > charged, payment_status values (free text?), refunds.
--   * Billing rows with no matching encounter (orphans) fall out of an inner join: how much money is that?
--   * NEVER join through a diagnosis/procedure bridge when summing money (double counting).
SET search_path TO clinical, public;

-- <your query here>
