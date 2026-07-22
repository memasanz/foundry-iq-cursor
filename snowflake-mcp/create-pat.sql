-- =============================================================================
-- Create a Programmatic Access Token (PAT) for the Finance MCP Server.
-- Run as yourself (MEGAN.MASANZ). The token is restricted to FINANCE_BRAIN_RO,
-- which has exactly the access the MCP server needs (SELECT on the semantic view,
-- USAGE on CONTOSO_WH) and nothing more.
--
-- IMPORTANT:
--   * Copy the "token_secret" value from the result — it is shown ONLY once.
--   * A network policy must be attached to your user or the account, otherwise
--     PAT creation/use is rejected. If you get a policy error, ask an admin to run:
--         -- (ACCOUNTADMIN)
--         -- CREATE NETWORK POLICY finance_pat_policy ALLOWED_IP_LIST = ('0.0.0.0/0');
--         -- ALTER USER MEGAN.MASANZ SET NETWORK_POLICY = finance_pat_policy;
--     (Scope ALLOWED_IP_LIST to your real egress IPs for production.)
-- =============================================================================

ALTER USER MEGAN.MASANZ ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = 'FINANCE_BRAIN_RO'
  DAYS_TO_EXPIRY = 90
  COMMENT = 'PAT for Finance Performance MCP server (Cortex Analyst)';

-- To list / rotate / remove later:
--   SHOW PROGRAMMATIC ACCESS TOKENS FOR USER MEGAN.MASANZ;
--   ALTER USER MEGAN.MASANZ REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;
