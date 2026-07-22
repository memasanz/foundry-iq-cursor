-- =============================================================================
-- Row-Level Security for the Finance MCP Server
-- Run as ACCOUNTADMIN.
--
-- Enforces per-role access to finance data. Applies to BOTH Cortex Analyst
-- (Finance_Performance_Analyst) and the SQL_Execution_Tool, because the policy
-- lives on the base tables.
--
-- Full-access roles (see everything): ACCOUNTADMIN, SYSADMIN, FINANCE_BRAIN_RO
-- Scoped roles (see only mapped cells): FINANCE_<REGION>_RO
-- =============================================================================

USE ROLE ACCOUNTADMIN;
USE WAREHOUSE CONTOSO_WH;
USE DATABASE FINANCE_DB;
USE SCHEMA CORE;

-- ---------------------------------------------------------------------------
-- 1. Mapping table: which role can see which cell.
--    Definer-rights lookup inside the policy => scoped users never read this.
-- ---------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS FINANCE_DB.CORE.CELL_ACCESS_MAP (
    ROLE_NAME STRING NOT NULL,
    CELL_ID   STRING NOT NULL,
    CONSTRAINT pk_cell_access_map PRIMARY KEY (ROLE_NAME, CELL_ID)
);

-- ---------------------------------------------------------------------------
-- 2. Row access policy. References ONLY the mapping table (no recursion).
-- ---------------------------------------------------------------------------
CREATE OR REPLACE ROW ACCESS POLICY FINANCE_DB.CORE.CELL_ACCESS_RAP
    AS (cell_id STRING) RETURNS BOOLEAN ->
        CURRENT_ROLE() IN ('ACCOUNTADMIN', 'SYSADMIN', 'FINANCE_BRAIN_RO')
        OR EXISTS (
            SELECT 1
            FROM FINANCE_DB.CORE.CELL_ACCESS_MAP m
            WHERE m.ROLE_NAME = CURRENT_ROLE()
              AND m.CELL_ID   = cell_id
        );

-- ---------------------------------------------------------------------------
-- 3. Apply the policy to the base tables (the view inherits filtering).
--    On re-runs, first detach with: ALTER TABLE <t> DROP ROW ACCESS POLICY FINANCE_DB.CORE.CELL_ACCESS_RAP;
-- ---------------------------------------------------------------------------
ALTER TABLE FINANCE_DB.CORE.DIM_CELL
    ADD ROW ACCESS POLICY FINANCE_DB.CORE.CELL_ACCESS_RAP ON (CELL_ID);

ALTER TABLE FINANCE_DB.CORE.FACT_CELL_FINANCIALS
    ADD ROW ACCESS POLICY FINANCE_DB.CORE.CELL_ACCESS_RAP ON (CELL_ID);

ALTER TABLE FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE
    ADD ROW ACCESS POLICY FINANCE_DB.CORE.CELL_ACCESS_RAP ON (CELL_ID);

-- ---------------------------------------------------------------------------
-- 4. Create scoped region roles + grant them everything needed to use the
--    MCP server against the semantic view, then populate the access map.
--    (Repeat the block per region; APAC / EMEA / GLOBAL / LATAM / NA shown.)
-- ---------------------------------------------------------------------------
USE ROLE USERADMIN;
CREATE ROLE IF NOT EXISTS FINANCE_APAC_RO;
CREATE ROLE IF NOT EXISTS FINANCE_EMEA_RO;
CREATE ROLE IF NOT EXISTS FINANCE_GLOBAL_RO;
CREATE ROLE IF NOT EXISTS FINANCE_LATAM_RO;
CREATE ROLE IF NOT EXISTS FINANCE_NA_RO;

USE ROLE ACCOUNTADMIN;

-- Grant the base access each scoped role needs (loop over the 5 roles).
-- USAGE on db/schema/warehouse, SELECT on view + tables, USAGE on MCP server.
EXECUTE IMMEDIATE $$
DECLARE
  roles ARRAY := ARRAY_CONSTRUCT('FINANCE_APAC_RO','FINANCE_EMEA_RO','FINANCE_GLOBAL_RO','FINANCE_LATAM_RO','FINANCE_NA_RO');
  r STRING;
BEGIN
  FOR i IN 0 TO ARRAY_SIZE(roles)-1 DO
    r := roles[i]::STRING;
    EXECUTE IMMEDIATE 'GRANT USAGE ON DATABASE FINANCE_DB TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT USAGE ON SCHEMA FINANCE_DB.CORE TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT USAGE ON WAREHOUSE CONTOSO_WH TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT SELECT ON SEMANTIC VIEW FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT SELECT ON TABLE FINANCE_DB.CORE.DIM_CELL TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT SELECT ON TABLE FINANCE_DB.CORE.FACT_CELL_FINANCIALS TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT SELECT ON TABLE FINANCE_DB.CORE.FACT_CELL_PERFORMANCE_SCORE TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT SELECT ON VIEW FINANCE_DB.CORE.FINANCE_PERFORMANCE_VW TO ROLE ' || r;
    EXECUTE IMMEDIATE 'GRANT USAGE ON MCP SERVER FINANCE_DB.CORE.FINANCE_MCP_SERVER TO ROLE ' || r;
  END FOR;
  RETURN 'granted';
END;
$$;

-- Populate the access map by region (rebuild from scratch each run).
DELETE FROM FINANCE_DB.CORE.CELL_ACCESS_MAP
 WHERE ROLE_NAME IN ('FINANCE_APAC_RO','FINANCE_EMEA_RO','FINANCE_GLOBAL_RO','FINANCE_LATAM_RO','FINANCE_NA_RO');

INSERT INTO FINANCE_DB.CORE.CELL_ACCESS_MAP (ROLE_NAME, CELL_ID)
SELECT 'FINANCE_APAC_RO',   CELL_ID FROM FINANCE_DB.CORE.DIM_CELL WHERE REGION = 'APAC'          UNION ALL
SELECT 'FINANCE_EMEA_RO',   CELL_ID FROM FINANCE_DB.CORE.DIM_CELL WHERE REGION = 'EMEA'          UNION ALL
SELECT 'FINANCE_GLOBAL_RO', CELL_ID FROM FINANCE_DB.CORE.DIM_CELL WHERE REGION = 'Global'        UNION ALL
SELECT 'FINANCE_LATAM_RO',  CELL_ID FROM FINANCE_DB.CORE.DIM_CELL WHERE REGION = 'LATAM'         UNION ALL
SELECT 'FINANCE_NA_RO',     CELL_ID FROM FINANCE_DB.CORE.DIM_CELL WHERE REGION = 'North America';

-- Verify
SELECT ROLE_NAME, COUNT(*) AS cells FROM FINANCE_DB.CORE.CELL_ACCESS_MAP GROUP BY ROLE_NAME ORDER BY ROLE_NAME;
