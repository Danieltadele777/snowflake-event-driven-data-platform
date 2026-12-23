-- Project 2. Run each section separately in Snowsight.
-- Assumes append-only Bronze events with valid keys and event timestamps.
-- Existing streams keep their offsets. Never replace a live stream to replay rows.
CREATE STREAM IF NOT EXISTS LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM
    ON TABLE LIVE_PAYMENTS.BRONZE.RAW_PAYMENTS SHOW_INITIAL_ROWS = TRUE;

CREATE SCHEMA IF NOT EXISTS LIVE_PAYMENTS.SILVER;
CREATE TABLE IF NOT EXISTS LIVE_PAYMENTS.SILVER.PAYMENTS (
    transaction_id VARCHAR NOT NULL, customer_id VARCHAR, amount NUMBER(18,2),
    status VARCHAR, event_time TIMESTAMP_NTZ NOT NULL, source_file VARCHAR,
    ingested_at TIMESTAMP_LTZ
);

-- Preview only. Row ID breaks remaining ties mechanically, not by business priority.
-- Assume equal event timestamps for one transaction have equivalent payloads.
SELECT transaction_id, customer_id, amount, status, event_time, source_file, ingested_at
FROM LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM
WHERE METADATA$ACTION = 'INSERT'
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY transaction_id
    ORDER BY event_time DESC NULLS LAST, ingested_at DESC NULLS LAST, METADATA$ROW_ID
) = 1;

-- One committed MERGE advances the offset for the full input batch.
MERGE INTO LIVE_PAYMENTS.SILVER.PAYMENTS t
USING (
    SELECT transaction_id, customer_id, amount, status, event_time, source_file, ingested_at
    FROM LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM
    WHERE METADATA$ACTION = 'INSERT'
    QUALIFY ROW_NUMBER() OVER (
        PARTITION BY transaction_id
        ORDER BY event_time DESC NULLS LAST, ingested_at DESC NULLS LAST, METADATA$ROW_ID
    ) = 1
) s ON t.transaction_id = s.transaction_id
WHEN MATCHED AND s.event_time > t.event_time THEN UPDATE SET
    customer_id = s.customer_id, amount = s.amount, status = s.status,
    event_time = s.event_time, source_file = s.source_file, ingested_at = s.ingested_at
WHEN NOT MATCHED THEN INSERT
    (transaction_id, customer_id, amount, status, event_time, source_file, ingested_at)
VALUES
    (s.transaction_id, s.customer_id, s.amount, s.status, s.event_time, s.source_file, s.ingested_at);

-- Initial sample only, assuming no concurrent arrivals: 4 / 3 / 0.
SELECT (SELECT COUNT(*) FROM LIVE_PAYMENTS.BRONZE.RAW_PAYMENTS) AS bronze_events,
       (SELECT COUNT(*) FROM LIVE_PAYMENTS.SILVER.PAYMENTS) AS silver_payments,
       (SELECT COUNT(*) FROM LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM) AS pending_events;
SELECT * FROM LIVE_PAYMENTS.SILVER.PAYMENTS ORDER BY transaction_id;
