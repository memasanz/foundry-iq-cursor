-- =============================================================================
-- ARCHIVED REFERENCE (reconstructed) — superseded by ../create-mcp-server-with-generic.sql
--
-- Original SYSADMIN attempt to create the Finance MCP Server.
-- This FAILED at the time because SYSADMIN lacked the CREATE MCP SERVER
-- privilege and could not read the ACCOUNTADMIN-owned semantic view.
-- Kept only as a historical record of the first attempt. Do NOT run.
-- =============================================================================

USE ROLE SYSADMIN;
USE WAREHOUSE CONTOSO_WH;
USE DATABASE FINANCE_DB;
USE SCHEMA CORE;

CREATE OR REPLACE MCP SERVER finance_mcp_server FROM SPECIFICATION
$$
tools:
  - name: "Finance_Performance_Analyst"
    identifier: "FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW"
    type: "CORTEX_ANALYST_MESSAGE"
    description: "Natural-language questions over the Finance Performance semantic model (uses Cortex Analyst)."
    title: "Finance Performance Analyst"
$$;

GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_BRAIN_RO;

SHOW MCP SERVERS IN SCHEMA FINANCE_DB.CORE;
