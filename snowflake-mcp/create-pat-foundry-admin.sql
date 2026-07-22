-- =============================================================================
-- Mint the PAT used by Azure AI Search (storedHeaders / portal UI) to reach the
-- Snowflake Finance MCP server.
--
-- WHY SNOWSIGHT: Snowflake masks the token_secret ("******") over the SQL API, so
-- the secret can ONLY be read in the Snowsight worksheet UI. Run this there, logged
-- in as MEGANMASANZ (ACCOUNTADMIN), then copy the token_secret cell from the result.
--
-- The PAT is minted for the service identity FOUNDRY_ADMIN and restricted to
-- FINANCE_BRAIN_RO (all 5 regions) -- the same identity the OAuth path already maps to,
-- so the portal KB returns the full data set.
-- =============================================================================

USE ROLE ACCOUNTADMIN;

-- ---------------------------------------------------------------------------
-- PREREQUISITE: a PAT cannot be USED unless its user has a network policy.
-- FOUNDRY_ADMIN is OAuth-only and had none, so PAT auth returned 394400
-- "Programmatic access token is invalid" until this policy was attached.
-- Azure AI Search calls Snowflake from rotating Azure egress IPs (not your
-- workstation), so for the storedHeaders/portal path the policy must allow any
-- IP. It is attached ONLY to the service user FOUNDRY_ADMIN, so human logins
-- keep their own restrictions. Tighten ALLOWED_IP_LIST for production.
-- ---------------------------------------------------------------------------
CREATE NETWORK POLICY IF NOT EXISTS finance_svc_open_policy
  ALLOWED_IP_LIST = ('0.0.0.0/0')
  COMMENT = 'Allow Azure AI Search egress + workstation to use FOUNDRY_ADMIN PAT (dev)';
ALTER USER FOUNDRY_ADMIN SET NETWORK_POLICY = finance_svc_open_policy;

-- Remove any prior token of this name (ignore "does not exist" the first time).
ALTER USER FOUNDRY_ADMIN REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;

-- Mint a fresh 90-day, role-restricted PAT.
ALTER USER FOUNDRY_ADMIN ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = 'FINANCE_BRAIN_RO'
  DAYS_TO_EXPIRY = 90
  COMMENT = 'PAT for Azure AI Search storedHeaders (portal UI) -> Finance MCP';

-- >>> COPY the value in the "token_secret" column of the result grid. Shown ONCE. <<<

-- Manage later:
--   SHOW PROGRAMMATIC ACCESS TOKENS FOR USER FOUNDRY_ADMIN;
--   ALTER USER FOUNDRY_ADMIN REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;
