-- =============================================================================
-- Create a dedicated SERVICE user + PAT for Azure AI Search (storedHeaders / portal UI)
-- to reach the Snowflake Finance MCP server.
--
-- WHY A SERVICE USER (not FOUNDRY_ADMIN / MEGANMASANZ):
--   This account enforces MFA. PATs for TYPE = PERSON users are rejected under MFA
--   ("394400 Programmatic access token is invalid"). TYPE = SERVICE users are exempt
--   from MFA and are the supported identity for programmatic PAT/key-pair auth.
--   FOUNDRY_SVC is restricted to FINANCE_BRAIN_RO -> all 5 regions (same data scope
--   as the OAuth path), but has none of MEGANMASANZ's admin power.
--
-- WHY SNOWSIGHT: Snowflake masks the token_secret ("******") over the SQL API, so the
-- secret can ONLY be read in the Snowsight worksheet UI. Run this there as ACCOUNTADMIN.
--
-- HOW TO RUN: select ALL statements and use "Run All" (Ctrl/Cmd+Shift+Enter), then copy
-- the token_secret cell from the LAST statement's result grid.
-- =============================================================================

USE ROLE ACCOUNTADMIN;

-- 1) Dedicated service identity (no password / MFA; PAT + key-pair only).
CREATE USER IF NOT EXISTS FOUNDRY_SVC
  TYPE = SERVICE
  DEFAULT_ROLE = FINANCE_BRAIN_RO
  DEFAULT_WAREHOUSE = CONTOSO_WH
  COMMENT = 'Service identity for Azure AI Search storedHeaders PAT -> Finance MCP';

-- 2) Grant the all-regions read role (RLS keys on CURRENT_ROLE()).
GRANT ROLE FINANCE_BRAIN_RO TO USER FOUNDRY_SVC;

-- 3) PATs require a network policy on the user. Reuse the dev allow-all policy
--    (Azure AI Search calls from rotating Azure egress IPs). Tighten for production.
CREATE NETWORK POLICY IF NOT EXISTS finance_svc_open_policy
  ALLOWED_IP_LIST = ('0.0.0.0/0')
  COMMENT = 'Allow Azure AI Search egress + workstation to use the service PAT (dev)';
ALTER USER FOUNDRY_SVC SET NETWORK_POLICY = finance_svc_open_policy;

-- 4) Mint the PAT. The token_secret is shown ONCE in the result grid -- copy it.
ALTER USER FOUNDRY_SVC ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = 'FINANCE_BRAIN_RO'
  DAYS_TO_EXPIRY = 90
  COMMENT = 'PAT for Azure AI Search storedHeaders (portal UI) -> Finance MCP';

-- >>> COPY the value in the "token_secret" column of the LAST result. <<<

-- Manage later:
--   SHOW PROGRAMMATIC ACCESS TOKENS FOR USER FOUNDRY_SVC;
--   ALTER USER FOUNDRY_SVC REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;
