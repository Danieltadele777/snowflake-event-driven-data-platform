-- Project 2. Run each section separately in Snowsight.
-- Assumes append-only Bronze events with valid keys and event timestamps.
-- Existing streams keep their offsets. Never replace a live stream to replay rows.
CREATE STREAM IF NOT EXISTS LIVE_PAYMENTS.BRONZE.PAYMENTS_STREAM
    ON TABLE LIVE_PAYMENTS.BRONZE.RAW_PAYMENTS SHOW_INITIAL_ROWS = TRUE;
