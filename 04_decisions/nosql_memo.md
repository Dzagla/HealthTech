<!--
  NoSQL memo (inside deliverable 3). Draft half a page in topic 12 continued; finish with your numbers.
  Five parts in this order (Learning Path 12.1):
   1. THE RECOMMENDATION FIRST (1-2 sentences): the "move to MongoDB" half vs the "add indexes" half. Dr Mensah wants a professional view on BOTH.
   2. What the data and questions are like (highly connected, cross-record, known + ad-hoc reports).
   3. Why that points where it points: ACCESS PATTERN, not technology. Say what would have to be true for the other answer to be right.
   4. Where the other answer DOES fit: name 1-2 real workloads (session state, cached report output, append-only audit log, free-shape documents) - don't dismiss it wholesale.
   5. What you could not verify; the cost of your own recommendation (more tables, a schedule, an owner).
  Include: which workloads suit a document/key-value store, and why the rest stay relational.
  Traps: a feature comparison table instead of a recommendation; importing CAP/replica problems a single-node server doesn't have
  (use eventual consistency only as an argument against moving the CLINICAL record to a distributed store);
  not mentioning the indexes-alone measurement you took (03_measurement section C).
  Constraint reminder: "no new products this year", everything stays on PostgreSQL.
-->

# Storage memo: relational vs document / key-value

**Recommendation:** 

## The data and the questions
## Why this points where it does
## Where a non-relational store would genuinely fit
## What I could not verify / what this costs
