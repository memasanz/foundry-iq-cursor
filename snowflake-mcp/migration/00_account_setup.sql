-- =============================================================
-- 00_account_setup.sql
-- Run FIRST on the brand-new (paid / non-trial) Snowflake account.
-- Creates the warehouse, database, and schema that everything else expects.
-- Run as ACCOUNTADMIN.
-- =============================================================
USE ROLE ACCOUNTADMIN;

CREATE WAREHOUSE IF NOT EXISTS CONTOSO_WH
  WAREHOUSE_SIZE = 'XSMALL'
  AUTO_SUSPEND = 60
  AUTO_RESUME = TRUE
  INITIALLY_SUSPENDED = TRUE
  COMMENT = 'Finance MCP compute (auto-suspends after 60s idle to keep cost tiny)';

CREATE DATABASE IF NOT EXISTS FINANCE_DB;
CREATE SCHEMA   IF NOT EXISTS FINANCE_DB.CORE;

-- Optional but recommended: a hard monthly spend ceiling (~$20 at $2/credit).
-- Uncomment to enable.
-- CREATE RESOURCE MONITOR IF NOT EXISTS dev_cap WITH
--   CREDIT_QUOTA = 10 FREQUENCY = MONTHLY START_TIMESTAMP = IMMEDIATELY
--   TRIGGERS ON 75 PERCENT DO NOTIFY ON 100 PERCENT DO SUSPEND;
-- ALTER WAREHOUSE CONTOSO_WH SET RESOURCE_MONITOR = dev_cap;

SELECT 'account setup complete' AS status;
