-- =============================================================================
-- Onboard a user to the Finance MCP Server
-- =============================================================================
-- Two parts:
--   PART A (ACCOUNTADMIN) — grant the person the right region role.
--   PART B (the person)   — mint their own PAT restricted to that role.
--
-- The MCP server + row-access policy already exist and enforce governance, so
-- onboarding is just: give a role, mint a scoped token.
--
-- Fill in the two placeholders, then run each part as the indicated role.
--   <USER>  = the person's Snowflake login (e.g. JANE.DOE). Quote if it contains
--             a dot: "JANE.DOE".
--   <ROLE>  = one of the region roles (their data scope):
--               FINANCE_BRAIN_RO   -> ALL regions (full access)
--               FINANCE_APAC_RO    -> APAC only
--               FINANCE_EMEA_RO    -> EMEA only
--               FINANCE_GLOBAL_RO  -> Global only
--               FINANCE_LATAM_RO   -> LATAM only
--               FINANCE_NA_RO      -> North America only
-- =============================================================================


-- =========================================================================
-- PART A — ADMIN: grant the region role to the user.  Run as ACCOUNTADMIN.
-- =========================================================================
USE ROLE ACCOUNTADMIN;

-- Give the person their data-scope role.
GRANT ROLE <ROLE> TO USER "<USER>";

-- The region roles already have USAGE on the DB/schema/warehouse/MCP server and
-- SELECT on the semantic view + tables (see rls-setup.sql), so nothing else is
-- needed for data access.

-- Network policy: PATs are rejected unless a network policy allows the user's
-- egress IP. Either attach the shared policy...
--   ALTER USER "<USER>" SET NETWORK_POLICY = finance_pat_policy;
-- ...or add their IP to the existing policy (production: scope to real IPs):
--   ALTER NETWORK POLICY finance_pat_policy SET ALLOWED_IP_LIST = ('73.5.187.222','<their.ip.here>');

-- Confirm the grant.
SHOW GRANTS TO USER "<USER>";


-- =========================================================================
-- PART B — THE PERSON: mint your own PAT.  Run as yourself.
-- =========================================================================
-- Copy the token_secret from the result — it is shown ONLY once.
-- ROLE_RESTRICTION must match the role granted in Part A.

ALTER USER "<USER>" ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = '<ROLE>'
  DAYS_TO_EXPIRY = 90
  COMMENT = 'PAT for Finance Performance MCP server';

-- Put the returned token in your MCP client config (see mcp-client-config.json),
-- pointed at:
--   https://rezvpii-ni47513.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server

-- Manage the token later:
--   SHOW PROGRAMMATIC ACCESS TOKENS FOR USER "<USER>";
--   ALTER USER "<USER>" REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;


-- =========================================================================
-- OPTIONAL — verify the scope worked (run as the person, after minting).
-- Full-access roles return 5 regions; a scoped role returns only theirs.
-- =========================================================================
-- USE ROLE <ROLE>;
-- SELECT * FROM SEMANTIC_VIEW(
--   FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW
--   DIMENSIONS CELL.REGION
--   METRICS FINANCIALS.TOTAL_REVENUE
-- ) ORDER BY 1;
