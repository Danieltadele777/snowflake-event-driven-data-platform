# Event-driven payment ingestion with Snowpipe

Amazon S3 · Amazon SQS · Snowflake · SQL

When a payment CSV lands in S3, Snowpipe appends its events to a Bronze table. Each row retains the source filename and ingestion timestamp. No scheduled job or manual COPY is needed after setup.

## Why four rows for three transactions?

The sample captures TX001 twice. It was pending at 10:00:01 and approved four seconds later. Both events matter for an audit trail. The grain of this table is one row per source event. Counting rows as payments or summing every amount would double-count TX001.

| Transaction | Customer | Amount | Status | Event time |
|---|---|---:|---|---|
| TX001 | C101 | 150.00 | PENDING | 10:00:01 |
| TX002 | C102 | 250.00 | APPROVED | 10:00:02 |
| TX003 | C103 | 900.00 | DECLINED | 10:00:03 |
| TX001 | C101 | 150.00 | APPROVED | 10:00:05 |

## Architecture

```mermaid
flowchart TD
  A[Amazon S3] -->|Object created| B[S3 event notification]
  B --> C[Snowflake-managed SQS queue]
  C -->|File notification| D[Snowpipe]
  A -->|CSV data| E[External stage]
  E --> D
  D --> F[BRONZE.RAW_PAYMENTS]
```

**Implementation status.** The original lab used an existing external stage with stored credentials. I observed rows in Snowflake after uploading the CSV. The role-based storage integration returned an STS AssumeRole denial. The IAM templates below document that separate setup path. The verification queries let you confirm the responsible pipe and exact counts in your own run.

## Reproduce the lab

Use a sandbox account and synthetic data. Snowpipe, query compute and cloud storage may incur charges. Use an authorized deployment role and a running warehouse for inspection queries.

1. Choose a private S3 bucket and reserve the prefix `live_payments/incoming/`. Run [01_setup.sql](sql/01_setup.sql) in a fresh lab database or review existing object definitions before reuse.
2. **Existing stage route used in the lab.** In [02_pipe.sql](sql/02_pipe.sql), replace `SOURCE_DB.RAW.S3_STAGE` in both places with a stage pointing to your bucket root. If your stage already points at the incoming folder, remove the appended path. Run LIST first, then create the pipe. An empty listing confirms listing access only.
3. **Alternative IAM route.** If you need a new stage, follow [the IAM guide](aws/README.md) before step 2. Use only one route.
4. Copy the notification_channel ARN returned by SHOW PIPES. Open the **bucket** in S3, then Properties → Event notifications → Create event notification. Use the settings below. Check for overlapping rules before saving. Keep unrelated rules intact.
5. After saving, upload [payments_001.csv](sample/payments_001.csv) once under the reserved prefix. Allow time for asynchronous ingestion. Run [03_verify.sql](sql/03_verify.sql). Avoid manual COPY during the test so the load history identifies the ingestion path.

| S3 setting | Value |
|---|---|
| Name | snowpipe-live-payments |
| Prefix | live_payments/incoming/ |
| Suffix | .csv |
| Events | All object create events |
| Destination | SQS queue → Enter SQS queue ARN → notification_channel |

## Acceptance and troubleshooting

Expected on a clean run: COPY_HISTORY shows PAYMENTS_PIPE, Loaded, four rows and zero errors. The sample check should return PASS. These are acceptance criteria, not captured query output.

- Empty load history? Check the bucket prefix, case-sensitive suffix, queue ARN and pipe status. Confirm the upload occurred after the rule was saved.
- Load failed? Inspect FIRST_ERROR_MESSAGE and check object read permissions, encryption and CSV format.
- STS AssumeRole denied? Compare the role ARN, trusted principal and external ID. Resolve role assumption before testing S3 reads.
- For another test use a new filename. Replaying the same business events under a different name can duplicate Bronze rows.

For a local fixture check run `python3 tests/check_sample.py` from the repository root. This checks sample data only.

## Scope and cleanup

This milestone ends at Bronze. The next exercise will use a stream and a triggered task to maintain current payment status. Keep the table and pipe for that exercise. When retiring this lab, remove only its dedicated S3 notification, drop the lab pipe and review dependent objects before removing any other resources. Preserve shared stages and queues.

[Snowpipe on S3](https://docs.snowflake.com/en/user-guide/data-load-snowpipe-auto-s3) · [COPY_HISTORY](https://docs.snowflake.com/en/sql-reference/functions/copy_history)
