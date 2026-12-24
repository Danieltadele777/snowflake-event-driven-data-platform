# Role-Restricted AI Access with Snowflake Cortex Analyst

**Snowflake Event-Driven Data Platform | Payment analytics**

Can Support investigate a refund without gaining access to company-wide financial metrics? I tested that boundary with the same SQL query under two roles, then checked the approved amount in Cortex Analyst.

| Access test | Observed result |
|---|---|
| Finance · [semantic view](docs/screenshots/semantic-finance.webp) | 7 transactions · 305.00 approved · 400.00 refunded |
| Support · [same query](docs/screenshots/semantic-support.webp) | Snowflake blocked access at the Gold schema |
| Support · governed detail view | 3 assigned transactions with amounts masked |
| Cortex Analyst · [Playground](docs/screenshots/semantic-approved.webp) | 305.00 approved under ACCOUNTADMIN |

## Role-restricted semantic view

I defined payment metrics once in [GOLD.PAYMENT_ANALYTICS](sql/07_semantic/11_payment_analytics.sql). Each transaction contributes its **current** status. A refunded payment drops out of the approved total even if an earlier event recorded an approval.

| Finance can query the metrics | Support cannot access Gold |
|---|---|
| [![Finance result](docs/screenshots/semantic-finance.webp)](docs/screenshots/semantic-finance.webp) | [![Support authorization error](docs/screenshots/semantic-support.webp)](docs/screenshots/semantic-support.webp) |

The [role tests](tests/semantic_access.sql) disable secondary roles to isolate each primary role. Support retains access to the filtered, masked detail view. Snowflake enforces the Gold boundary through privileges independently of prompt wording.

### What did Cortex Analyst return?

“What is the total amount of currently approved payments?” returned **305.00**. A [second question grouped transactions by status](docs/screenshots/semantic-counts.webp) and returned 4 approved, 2 refunded and 1 declined.

![Cortex Analyst approved amount under ACCOUNTADMIN](docs/screenshots/semantic-approved.webp)

**Scope of the evidence.** The Playground results validate the metrics under ACCOUNTADMIN. The Finance and Support tests validate SQL access to the semantic view. Repeating the prompts in separate business-role sessions remains an additional end-to-end check.

A similar separation matters in healthcare and pharma. A coordinator may need to check an assigned case while a finance team analyzes reimbursement totals. This example uses synthetic payments and makes no regulatory compliance claim.

## Pipeline overview

**AWS S3 · Amazon SQS · Snowpipe · Streams · Triggered Tasks · Dynamic Tables · SQL · RBAC**

I built an event-driven payment pipeline on AWS and Snowflake to answer three questions. What happened to each payment? What is its current status? Which details can each team see?

Four synthetic files contained **15 payment events across 7 transactions**. I kept the original events for reconciliation, built a current-state model for operations and published eight metrics for Finance. Support could investigate three assigned transactions without seeing any payment amounts.

[Data modeling](#data-landscape-and-modeling) · [Incremental processing](#incremental-processing-and-data-quality) · [Security evidence](#security-and-data-governance) · [Validated results](#validated-results)

## AWS infrastructure and access design

I configured a dedicated S3 landing path, `live_payments/incoming/`, and separated file access from event delivery. This let me control which files Snowflake could read independently of which uploads triggered ingestion.

### IAM role and policies

I created `SnowflakeLivePaymentsRole` and attached a customer-managed policy called `SnowflakeLivePaymentsReadPolicy`. I split access into two decisions.

- **What can the role do?** The [permissions policy](aws/read-policy.json) allows bucket-location discovery, listing within the incoming prefix and reading objects and their versions there. I excluded upload and delete permissions.
- **Who can assume the role?** I configured the [trust policy](aws/trust-policy.json) with Snowflake’s IAM principal and required the external ID associated with the [storage integration](aws/integration.sql).

[AWS policy attachment](docs/screenshots/iam-permissions.webp) · [Configuration and validation notes](aws)

**Deployment status.** AWS STS denied the role assumption during validation. I used an existing credential-backed external stage for the successful end-to-end run. The role and policies are documented separately so the working access path is clear.

### S3 event delivery

I configured S3 to send object creation events for `.csv` files under the incoming prefix to the Snowflake-managed SQS queue. The notification identified the new object. [Snowpipe](sql/02_bronze/03_snowpipe.sql) then read the file through the external stage and appended its rows to Bronze. This removed the need to schedule a file-loading job.

## Event-driven architecture

```mermaid
flowchart TD
    S3[Amazon S3] -->|Object created| Q[Snowflake-managed SQS]
    Q -->|Notification| P[Snowpipe]
    S3 -->|CSV via external stage| P
    P --> B[Bronze · Raw events]
    B --> C[Snowflake Stream]
    C --> T[Triggered Task · MERGE]
    T --> S[Silver · Current payments]
    S --> G[Gold · Dynamic Table]
    S --> V[Secure view · Row and masking policies]
    V --> M[Gold · PAYMENT_ANALYTICS semantic view]
    M --> A[Cortex Analyst]
    M --> Q[Finance · Metrics]
    V --> F[Finance · All payments]
    V --> H[Support · Assigned customers]
    style B fill:#f9ddc0,color:#222
    style S fill:#e2e8f0,color:#222
    style G fill:#fceba5,color:#222
    style V fill:#c6f4df,color:#222
```

## Data landscape and modeling

The source files include a transaction ID, customer ID, amount, status and event timestamp. A customer can make several payments, and a single payment can change status several times. I used that relationship to define the **grain** of each model in the medallion architecture.

| Layer and model | What one row represents | Question it answers |
|---|---|---|
| [Bronze · RAW_PAYMENTS](sql/02_bronze/02_raw.sql) | One incoming CSV row, including repeated events | What did the source send, and in which file? |
| [Silver · PAYMENTS](sql/03_silver/05_payments.sql) | One current record per `TRANSACTION_ID` | What is the latest known state of this payment? |
| [Gold · PAYMENT_SUMMARY](sql/04_gold/07_summary.sql) | One portfolio-wide summary across all current transactions | How many payments are approved, refunded or declined, and for what amounts? |

**Why the key matters.** Customer C101 made two payments. TX001 was refunded for 150, while TX004 remained approved for 80. Partitioning by customer would have discarded one legitimate payment. Partitioning by transaction preserved both and allowed Finance to report the two amounts separately.

I kept `EVENT_TIME` for business ordering and `INGESTED_AT` for arrival tracking. I also retained `SOURCE_FILE` in Silver so I could trace a selected status back to its originating CSV.

## Incremental processing and data quality

I used a [Snowflake Stream](sql/02_bronze/04_stream.sql) for change data capture on Bronze. Snowpipe appends each status event, so a payment moving from pending to approved appears as two inserts. The [triggered Task](sql/03_silver/06_triggered_merge.sql) runs a MERGE when the stream indicates pending changes. A successful commit advances the stream offset while Bronze retains the event history.

### Deduplication within a batch

The second file contained two identical TX004 rows. The third file contained two distinct states for TX006. Both cases required one candidate per transaction before the MERGE.

```sql
QUALIFY ROW_NUMBER() OVER (
    PARTITION BY transaction_id
    ORDER BY event_time DESC NULLS LAST,
             ingested_at DESC NULLS LAST,
             METADATA$ROW_ID
) = 1
```

This kept one copy of TX004 and selected the 10:12 approval over the 10:11 pending event for TX006. The final row ID makes the selection repeatable. If two conflicting statuses share the same event time, a source sequence or an exception workflow would be needed to establish business priority.

### Late arrivals across batches

TX001 was refunded at 10:05. A later file carried an approval timestamped 10:04. The stream captured that arrival, and the update condition preserved the refund.

```sql
WHEN MATCHED AND s.event_time > t.event_time THEN UPDATE SET
    status = s.status, event_time = s.event_time
```

The window function ranks events within the incoming batch. The update condition compares that winner with the state already stored in Silver. A previously unseen transaction still qualifies for insertion even if its event time is old.

[Initial Stream capture](docs/screenshots/stream.webp) · [Task execution history](docs/results/task-history.csv) · [Monitoring SQL](sql/06_monitoring/10_history.sql)

### Gold reporting and refresh

I chose a Dynamic Table for the summary because all eight metrics can be expressed in one aggregate query over Silver. Snowflake maintains the result with incremental refresh and a one-minute target lag. That target describes desired freshness. Actual end-to-end latency can vary.

The fourth file tested a change that a count alone would miss. TX002 moved from approved to refunded, removing 250 from the approved total. TX007 added a new approval for 100. The approved count stayed at **four**, while the approved amount fell from **455 to 305**.

## Security and data governance

The business requirement was simple. Support needed to investigate payment status for assigned customers without seeing payment amounts. Finance needed the amounts to reconcile payments. I tested each role with secondary roles disabled.

| Role | Bronze | Direct Silver | Gold | Secure view | Amount |
|---|---|---|---|---|---|
| Engineer | Read | Read | Read | All rows | Visible |
| Finance | — | Read | Read | All rows | Visible |
| Support | — | — | — | C101 and C102 | Masked |

[Role grants](sql/05_governance/08_roles.sql) control object access. I removed direct Silver access for Support to close the route around the view. The [secure view](sql/05_governance/09_secure_view.sql) combines a row access policy with dynamic masking on the amount column. Unrecognized primary roles receive no rows.

**Finance and Support queried the same view.** The two captures below show the permitted results. The [intermediate masking test](docs/screenshots/support-masked.webp) shows all seven rows with amounts hidden before I applied row filtering.

| Finance · 7 rows, amounts visible | Support · 3 rows, amounts masked |
|---|---|
| [![Finance result](docs/screenshots/finance.webp)](docs/screenshots/finance.webp) | [![Restricted Support result](docs/screenshots/support-restricted.webp)](docs/screenshots/support-restricted.webp) |

This pattern also applies to pharmaceutical analytics. A study coordinator might see records for an assigned study while sensitive participant fields remain masked. The demo uses fixed customer assignments and synthetic payments. A production design would use reviewed entitlements and test all alternate access paths. This exercise makes no regulatory compliance claim.

## Validated results

| File | New events | Current transactions | Behavior tested |
|---|---:|---:|---|
| [001](data/payments_001.csv) | 4 | 3 | Pending to approved |
| [002](data/payments_002.csv) | 5 | 5 | Duplicate TX004 and late TX002 |
| [003](data/payments_003.csv) | 4 | 6 | Automatic merge and late TX001 |
| [004](data/payments_004.csv) | 2 | 7 | Refund and new approval flow through to Gold |

| Current status | Transactions | Amount |
|---|---:|---:|
| Approved | 4 | 305.00 |
| Refunded | 2 | 400.00 |
| Declined | 1 | 900.00 |

**57.14%** of transactions were currently approved. Measuring the original authorization rate would require the event history because a previously approved payment can be refunded.

[Gold export](docs/results/gold-summary.csv) · [Refresh configuration](docs/results/dynamic-table.csv)

## Verification

`python3 tests/check_sample.py` replays the fixtures locally, compares eight values against the Gold export and checks the expected Support population. The [reconciliation queries](tests/reconcile.sql) and [role tests](tests/access.sql) are separate Snowflake checks, including access attempts that should fail.

The numbered SQL files represent the final design in a fresh sandbox. In the original exercise I merged the first two files manually before enabling the task. The packaged task owns the MERGE for a clean deployment. Run only one consumer on this stream. The setup assumes an authorized administrator, COMPUTE_WH, an existing external stage and support for native masking and row access policies. [AWS configuration](aws) documents the stage placeholder.
