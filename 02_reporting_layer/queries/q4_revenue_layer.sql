-- Q4 against reporting.*: revenue by specialty x month.
-- Reads pre-computed reporting.agg_revenue_month_specialty (built from fact_billing + dim_date + dim_specialty;
-- added after fact-table scan spilled 6248kB sorting COUNT(DISTINCT encounter_id)).
-- Reports both billed (charge_amount) and collected (paid_amount); never filters by payment_status_raw.
-- Grand total reconciles 1:1 with clinical.billing (orphan bills preserved under 'Unknown' specialty).

SELECT billing_month,
       specialty_name,
       billing_rows,
       distinct_encounters,
       billed_revenue_charged,
       collected_revenue_paid
FROM reporting.agg_revenue_month_specialty
ORDER BY 1, billed_revenue_charged DESC;
