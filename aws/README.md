# AWS access and delivery

I created a dedicated IAM role, attached a [read policy](read-policy.json) and scoped object reads and listing to the incoming payment prefix. The [trust policy](trust-policy.json) specifies the Snowflake IAM principal and requires the integration's external ID. S3 permissions govern the role after assumption. The trust relationship governs who can assume it.

[Attached policy in IAM](../docs/screenshots/iam-permissions.webp)

**Validation boundary.** STS denied the role assumption during this exercise. The working Snowpipe used an existing credential-backed stage. The [integration SQL](integration.sql) and IAM templates document the separate role-based design. No live credentials, account IDs or external IDs are included.

| S3 notification | Configuration |
|---|---|
| Event | All object creation events |
| Filters | Prefix `live_payments/incoming/` and suffix `.csv` |
| Destination | Snowflake-managed SQS queue identified by the pipe's notification channel |

The queue carries file notifications. Snowpipe reads the CSV through the stage. A successful LIST alone does not demonstrate object read access.

The SQL uses a bucket-root stage placeholder. A prefix-scoped stage such as the integration template already contains the incoming path, so its reference ends at the stage root. An authorized deployment role needs access to all dependencies. Keep substituted values private.

[Snowflake S3 integrations](https://docs.snowflake.com/en/user-guide/data-load-s3-config-storage-integration) · [S3 event delivery](https://docs.snowflake.com/en/user-guide/data-load-snowpipe-auto-s3)
