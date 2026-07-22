-- =============================================================================
-- Create the full-access role FINANCE_BRAIN_RO and grant it the object-level
-- access the MCP server / semantic layer needs.
-- Run as ACCOUNTADMIN, AFTER 03_views.sql, BEFORE semantic-proc.sql.
--
-- Why this file exists: every other script (rls-setup, semantic-proc,
-- create-mcp-server, external-oauth-setup, create-pat) REFERENCES
-- FINANCE_BRAIN_RO but none CREATE it -- on the original account it was made by
-- hand. This script makes the full-access role reproducible on a fresh account.
--
-- Data scope: FINANCE_BRAIN_RO is a full-access role. The row-access policy
-- (CELL_ACCESS_RAP) allow-lists CURRENT_ROLE() IN (...,'FINANCE_BRAIN_RO'), so it
-- sees all regions without any CELL_ACCESS_MAP rows.
-- =============================================================================
USE ROLE USERADMIN;
CREATE ROLE IF NOT EXISTS FINANCE_BRAIN_RO;

USE ROLE ACCOUNTADMIN;

-- Object access needed to run the MCP tools against the semantic layer.
GRANT USAGE  ON DATABASE  FINANCE_DB                 TO ROLE FINANCE_BRAIN_RO;
GRANT USAGE  ON SCHEMA    FINANCE_DB.CORE            TO ROLE FINANCE_BRAIN_RO;
GRANT USAGE  ON WAREHOUSE CONTOSO_WH                TO ROLE FINANCE_BRAIN_RO;

GRANT SELECT ON SEMANTIC VIEW FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW TO ROLE FINANCE_BRAIN_RO;
GRANT SELECT ON VIEW  FINANCE_DB.CORE.FINANCE_PERFORMANCE_VW          TO ROLE FINANCE_BRAIN_RO;
GRANT SELECT ON TABLE FINANCE_DB.CORE.DIM_CELL                        TO ROLE FINANCE_BRAIN_RO;
GRANT SELECT ON TABLE FINANCE_DB.CORE.DIM_PERFORMANCE_DEFINITION      TO ROLE FINANCE_BRAIN_RO;
GRANT SELECT ON TABLE FINANCE_DB.CORE.FACT_CELL_FINANCIALS            TO ROLE FINANCE_BRAIN_RO;
GRANT SELECT ON TABLE FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE     TO ROLE FINANCE_BRAIN_RO;

-- USAGE on the procedure and MCP server are granted by semantic-proc.sql and
-- create-mcp-server-with-generic.sql respectively (run those after this).

SELECT 'FINANCE_BRAIN_RO ready' AS status;
