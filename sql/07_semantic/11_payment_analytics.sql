-- Fresh sandbox after the governed view and role grants.
CREATE SEMANTIC VIEW LIVE_PAYMENTS.GOLD.PAYMENT_ANALYTICS
TABLES (
  payments AS LIVE_PAYMENTS.GOVERNANCE.PAYMENTS_VIEW
    PRIMARY KEY (TRANSACTION_ID) COMMENT = 'One current state per transaction'
)
DIMENSIONS (
  payments.customer AS payments.CUSTOMER_ID,
  payments.payment_status AS payments.STATUS,
  payments.payment_date AS TO_DATE(payments.EVENT_TIME) COMMENT = 'Date of latest event'
)
METRICS (
  payments.total_transactions AS COUNT(payments.TRANSACTION_ID),
  payments.total_amount AS SUM(payments.AMOUNT),
  payments.approved_amount AS SUM(IFF(payments.STATUS = 'APPROVED', payments.AMOUNT, 0))
    COMMENT = 'Total amount of currently approved payments',
  payments.refunded_amount AS SUM(IFF(payments.STATUS = 'REFUNDED', payments.AMOUNT, 0))
)
COMMENT = 'Governed payment analytics for Finance and business reporting';

GRANT DATABASE ROLE SNOWFLAKE.CORTEX_ANALYST_USER TO ROLE PAYMENTS_FINANCE;
GRANT SELECT, REFERENCES ON SEMANTIC VIEW LIVE_PAYMENTS.GOLD.PAYMENT_ANALYTICS
  TO ROLE PAYMENTS_FINANCE;
