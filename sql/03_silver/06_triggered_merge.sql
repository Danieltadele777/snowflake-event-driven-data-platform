-- The task is the only consumer of this stream.
-- Equal event times are assumed to have equivalent payloads.
-- Row ID breaks remaining ties without implying business priority.
CREATE TASK LIVE_PAYMENTS.SILVER.PROCESS_PAYMENTS_TASK
    WAREHOUSE = COMPUTE_WH
    WHEN SYSTEM$STREAM_HAS_DATA('LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM')
AS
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

ALTER TASK LIVE_PAYMENTS.SILVER.PROCESS_PAYMENTS_TASK RESUME;
