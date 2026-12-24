-- Expected 7, 305.00, 400.00 with all four sample files.
USE ROLE PAYMENTS_FINANCE;
USE SECONDARY ROLES NONE;
USE WAREHOUSE COMPUTE_WH;
SELECT * FROM SEMANTIC_VIEW(
    LIVE_PAYMENTS.GOLD.PAYMENT_ANALYTICS
    METRICS payments.total_transactions, payments.approved_amount, payments.refunded_amount
);

-- Expected authorization error on GOLD. Run separately.
USE ROLE PAYMENTS_SUPPORT;
USE SECONDARY ROLES NONE;
USE WAREHOUSE COMPUTE_WH;
SELECT * FROM SEMANTIC_VIEW(
    LIVE_PAYMENTS.GOLD.PAYMENT_ANALYTICS
    METRICS payments.total_transactions, payments.approved_amount, payments.refunded_amount
);
