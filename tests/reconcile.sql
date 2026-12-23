-- Expected zero rows after all four files and a completed Gold refresh.
USE ROLE PAYMENTS_ENGINEER;
USE SECONDARY ROLES NONE;
USE WAREHOUSE COMPUTE_WH;
WITH latest AS (
    SELECT transaction_id, customer_id, amount, status, event_time
    FROM LIVE_PAYMENTS.BRONZE.RAW_PAYMENTS
    QUALIFY ROW_NUMBER() OVER (PARTITION BY transaction_id ORDER BY event_time DESC NULLS LAST) = 1
), silver AS (
    SELECT *, COUNT(*) OVER (PARTITION BY transaction_id) AS copies
    FROM LIVE_PAYMENTS.SILVER.PAYMENTS
)
SELECT l.transaction_id AS raw_id, s.transaction_id AS silver_id
FROM latest l FULL OUTER JOIN silver s ON l.transaction_id = s.transaction_id
WHERE l.transaction_id IS NULL OR s.transaction_id IS NULL OR s.copies <> 1
   OR l.event_time IS DISTINCT FROM s.event_time OR l.amount IS DISTINCT FROM s.amount
   OR l.customer_id IS DISTINCT FROM s.customer_id OR l.status IS DISTINCT FROM s.status;

SELECT 'Gold mismatch' AS issue
WHERE (SELECT COUNT(*) FROM LIVE_PAYMENTS.GOLD.PAYMENT_SUMMARY) <> 1
   OR NOT EXISTS (
       SELECT 1 FROM LIVE_PAYMENTS.GOLD.PAYMENT_SUMMARY
       WHERE total_transactions = 7 AND approved_transactions = 4
         AND declined_transactions = 1 AND refunded_transactions = 2
         AND approved_amount = 305 AND declined_amount = 900
         AND refunded_amount = 400 AND current_approved_pct = 57.14
   );
