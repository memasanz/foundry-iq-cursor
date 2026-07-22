-- =============================================================================
-- Recreate the Finance MCP Server with a CORTEX-FREE tool for the semantic model.
-- Run as ACCOUNTADMIN.
--
-- Tools:
--   1. Query_Semantic_Model  (GENERIC -> stored procedure QUERY_SEMANTIC_METRICS)
--      -> Deterministic, NON-Cortex access to the semantic view via SEMANTIC_VIEW().
--         Enforces RLS (proc is EXECUTE AS CALLER). No LLM, no Cortex.
--
-- Prereq: run semantic-proc.sql first (creates QUERY_SEMANTIC_METRICS).
-- =============================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE CONTOSO_WH;
USE DATABASE FINANCE_DB;
USE SCHEMA CORE;

CREATE OR REPLACE MCP SERVER finance_mcp_server FROM SPECIFICATION
$$
tools:
  - name: "Query_Semantic_Model"
    identifier: "FINANCE_DB.CORE.QUERY_SEMANTIC_METRICS"
    type: "GENERIC"
    description: "Query the Finance Performance semantic model directly (no LLM). Returns aggregated metrics grouped by the requested dimensions, as a JSON array. Row-level security is enforced by the caller's role. Available DIMENSIONS: CELL.CELL_NAME, CELL.REGION, CELL.INDUSTRY, FINANCIALS.FIN_FISCAL_PERIOD, PERF.PERF_FISCAL_PERIOD, PERF.PERFORMANCE_BAND. Available METRICS: FINANCIALS.TOTAL_REVENUE, FINANCIALS.TOTAL_COST, FINANCIALS.TOTAL_MARGIN, FINANCIALS.AVERAGE_MARGIN_PCT, FINANCIALS.TOTAL_PIPELINE, FINANCIALS.TOTAL_BOOKINGS, FINANCIALS.PIPELINE_COVERAGE_RATIO, PERF.AVERAGE_PERFORMANCE_SCORE. Provide comma-separated lists."
    title: "Query Semantic Model (no Cortex)"
    config:
      type: "procedure"
      warehouse: "CONTOSO_WH"
      input_schema:
        type: "object"
        properties:
          DIMENSIONS:
            description: "Comma-separated dimension names to group by, e.g. 'CELL.REGION' or 'CELL.REGION, FINANCIALS.FIN_FISCAL_PERIOD'. May be empty for a grand total."
            type: "string"
          METRICS:
            description: "Comma-separated metric names to aggregate, e.g. 'FINANCIALS.TOTAL_REVENUE' or 'FINANCIALS.TOTAL_REVENUE, FINANCIALS.TOTAL_MARGIN'."
            type: "string"
        required:
          - "METRICS"
$$;

-- Re-grant USAGE (CREATE OR REPLACE dropped prior grants)
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_BRAIN_RO;
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_APAC_RO;
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_EMEA_RO;
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_GLOBAL_RO;
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_LATAM_RO;
GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.finance_mcp_server TO ROLE FINANCE_NA_RO;

SHOW MCP SERVERS IN SCHEMA FINANCE_DB.CORE;
