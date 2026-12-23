# Optional role-based access

This is a template for an isolated lab. Role assumption remained unresolved in the original environment. Keep account-specific values outside the public repository.

1. In IAM → Policies create a customer-managed policy from [read-policy.json](read-policy.json) after replacing BUCKET_NAME. It allows listing and reading the lab prefix. Customer-managed encryption keys may require additional key permissions.
2. In IAM → Roles create a dedicated role, SnowflakeLivePaymentsRole, using your own AWS account as temporary trusted account with a unique external ID. Attach the read policy and copy the full role ARN.
3. Run the first two statements in [integration.sql](integration.sql) after substituting the ARN and bucket. Use a role authorized to create integrations.
4. In IAM → Roles → SnowflakeLivePaymentsRole → Trust relationships replace the temporary trust using [trust-policy.json](trust-policy.json). Substitute STORAGE_AWS_IAM_USER_ARN and STORAGE_AWS_EXTERNAL_ID from DESC INTEGRATION. Save. Keep the external ID condition.
5. Run the validation statement. Proceed only after successful validation. Create the stage, then replace both full stage references in sql/02_pipe.sql with @LIVE_PAYMENTS.BRONZE.LIVE_PAYMENTS_STAGE/ because this stage already includes the prefix. The pipe owner needs access to its referenced objects.
6. Verify ingestion using a fresh upload. Keep local substitutions private.

[Snowflake configuration guide](https://docs.snowflake.com/en/user-guide/data-load-s3-config-storage-integration)
