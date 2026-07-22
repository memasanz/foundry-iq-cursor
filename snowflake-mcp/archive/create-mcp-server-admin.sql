-- =============================================================================
-- ARCHIVED REFERENCE (reconstructed) — superseded by ../create-mcp-server-with-generic.sql
--
-- Original ACCOUNTADMIN script that created the Finance MCP Server with the
-- Cortex Analyst tool + built-in SQL execution tool.
-- The live server is now CORTEX-FREE (single GENERIC tool); this is kept only
-- as a record of the earlier Cortex-based definition. Do NOT run this to
-- reproduce the current server.
-- =============================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE CONTOSO_WH;
USE DATABASE FINANCE_DB;
USE SCHEMA CORE;

CREATE OR REPLACE MCP SERVER finance_mcp_server FROM SPECIFICATION
$$
tools:
  - name: "Finance_Performance_Analyst"
    identifier: "FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW"
    type: "CORTEX_ANALYST_MESSAGE"
    description: "Natural-language questions over the Finance Performance semantic model (uses Cortex Analyst). Generates governed SQL from a plain-English question."
    title: "Finance Performance Analyst"
  - name: "Execute_SQL"
    type: "SYSTEM_EXECUTE_SQL"
    description: "Execute read-only SQL against the account (governed by the caller's role)."
    title: "Execute SQL"
$$;

-- Grant USAGE so the runtime role can call the server.
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_BRAIN_RO;

SHOW MCP SERVERS IN SCHEMA FINANCE_DB.CORE;
