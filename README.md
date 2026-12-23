# Snowflake Event-Driven Data Pipeline

**AWS S3 · Amazon SQS · Snowpipe · Streams · Triggered Tasks · Dynamic Tables · SQL · RBAC**

I built a payment pipeline that preserves every incoming event, maintains one current record per transaction and limits the data each team can see. Four synthetic CSV files contained **15 events for 7 transactions**. Finance could see all seven amounts. Support could see **three transactions and zero amounts** through the same secure view.

[Security evidence](#security-and-data-governance) · [Pipeline SQL](sql) · [Validated results](#validated-results) · [Test cases](tests)

## Architecture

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
    V --> F[Finance · All payments]
    V --> H[Support · Assigned customers]
    style B fill:#f9ddc0,color:#222
    style S fill:#e2e8f0,color:#222
    style G fill:#fceba5,color:#222
    style V fill:#c6f4df,color:#222
```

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

**AWS IAM.** I created a dedicated role, attached a prefix-scoped S3 read policy and configured cross-account trust with an external ID. Role assumption remained unresolved. The successful ingestion used an existing credential-backed external stage. [IAM evidence and policy templates](aws)

## Engineering decisions

| Problem | Implementation |
|---|---|
| Files arrive unpredictably | S3 sends object notifications to SQS. [Snowpipe](sql/02_bronze/03_snowpipe.sql) loads the CSV and captures its filename. |
| A transaction changes status | Bronze keeps both events. A [Stream](sql/02_bronze/04_stream.sql) tracks changes committed to the raw table. |
| Duplicate rows arrive together | A [triggered Task](sql/03_silver/06_triggered_merge.sql) uses ROW_NUMBER and QUALIFY to select one event per transaction before MERGE. |
| An older event arrives later | Silver accepts updates only when the incoming event time is newer. |
| Reporting needs current totals | The [Gold Dynamic Table](sql/04_gold/07_summary.sql) maintains eight metrics with incremental refresh and a one-minute freshness target. |

### Why event order matters

TX001 was refunded at 10:05. A later file carried an approval timestamped 10:04. The stream captured that arrival, and the update condition preserved the refund.

```sql
WHEN MATCHED AND s.event_time > t.event_time THEN UPDATE SET
    status = s.status, event_time = s.event_time
```

This excerpt shows the update guard. The complete MERGE retains source and ingestion metadata. The input contract assumes append-only events and equivalent payloads for equal event timestamps. Conflicting ties would require a source sequence or exception workflow.

[Initial Stream capture](docs/screenshots/stream.webp) · [Task execution history](docs/results/task-history.csv) · [Monitoring SQL](sql/06_monitoring/10_history.sql)

## Validated results

| File | New events | Current transactions | Behavior tested |
|---|---:|---:|---|
| [001](data/payments_001.csv) | 4 | 3 | Pending to approved |
| [002](data/payments_002.csv) | 5 | 5 | Duplicate TX004 and late TX002 |
| [003](data/payments_003.csv) | 4 | 6 | Automatic merge and late TX001 |
| [004](data/payments_004.csv) | 2 | 7 | Refund and new approval flow through to Gold |

The final file moved TX002 from approved to refunded and added TX007. The approved count stayed at four while the approved amount fell from 455 to 305.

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
