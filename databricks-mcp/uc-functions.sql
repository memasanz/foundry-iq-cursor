-- =============================================================================
-- People Analytics — Unity Catalog functions for the Databricks managed MCP server
-- Target: people_catalog.core  (workspace adb-7405606829785771.11.azuredatabricks.net)
--
-- These SQL functions ARE the MCP "tools". Databricks' managed UC-Functions MCP
-- server auto-exposes every function in a schema at:
--   https://<workspace>/api/2.0/mcp/functions/people_catalog/core
-- The function COMMENT becomes the tool description; parameter COMMENTs become the
-- tool's argument descriptions, so keep them clear and specific.
--
-- All functions query the metric view people_membership_metric_view using the
-- MEASURE() aggregate. Governance is Unity Catalog: a caller only sees rows their
-- identity is permitted to (the per-user OAuth story for Foundry IQ).
--
-- Metric view (from Catalog Explorer):
--   Measures   : active_person_count, fte_from_allocations, average_allocation_pct
--   Dimensions : cell_id, person_name, role_title, employee_type, region, office
--   Built-in filter: assignment_status = 'Active'
-- Run this whole file with deploy_functions.py (Statement Execution API).
-- =============================================================================

-- Ensure the target schema is current (deploy_functions.py also sets these).
USE CATALOG people_catalog;
USE SCHEMA core;

-- ---------------------------------------------------------------------------
-- 1. Flexible filtered rollup — the primary "how many people / how much FTE" tool.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.people_metrics(
  p_region        STRING DEFAULT NULL COMMENT 'Optional region filter, e.g. EMEA, APAC, North America. NULL = all regions.',
  p_role          STRING DEFAULT NULL COMMENT 'Optional role/title filter, e.g. Partner, Consultant. NULL = all roles.',
  p_employee_type STRING DEFAULT NULL COMMENT 'Optional employee-type filter, e.g. FTE, Contractor. NULL = all types.',
  p_office        STRING DEFAULT NULL COMMENT 'Optional office filter. NULL = all offices.'
)
RETURNS TABLE(active_people BIGINT, fte DOUBLE, avg_allocation_pct DOUBLE)
COMMENT 'Active headcount, total FTE, and average allocation % for people, optionally filtered by region, role, employee type, and/or office. Omit an argument (leave NULL) to include everything on that dimension.'
RETURN
  SELECT MEASURE(active_person_count)   AS active_people,
         MEASURE(fte_from_allocations)   AS fte,
         MEASURE(average_allocation_pct) AS avg_allocation_pct
  FROM people_catalog.core.people_membership_metric_view
  WHERE (p_region        IS NULL OR region        = p_region)
    AND (p_role          IS NULL OR role_title    = p_role)
    AND (p_employee_type IS NULL OR employee_type = p_employee_type)
    AND (p_office        IS NULL OR office         = p_office);

-- ---------------------------------------------------------------------------
-- 2. Breakdown by region.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.people_by_region()
RETURNS TABLE(region STRING, active_people BIGINT, fte DOUBLE, avg_allocation_pct DOUBLE)
COMMENT 'Active headcount, FTE, and average allocation % broken down by region (one row per region, busiest first).'
RETURN
  SELECT region,
         MEASURE(active_person_count)   AS active_people,
         MEASURE(fte_from_allocations)   AS fte,
         MEASURE(average_allocation_pct) AS avg_allocation_pct
  FROM people_catalog.core.people_membership_metric_view
  GROUP BY region
  ORDER BY 2 DESC;

-- ---------------------------------------------------------------------------
-- 3. Breakdown by role/title.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.people_by_role()
RETURNS TABLE(role_title STRING, active_people BIGINT, fte DOUBLE, avg_allocation_pct DOUBLE)
COMMENT 'Active headcount, FTE, and average allocation % broken down by role/title (one row per role, largest first).'
RETURN
  SELECT role_title,
         MEASURE(active_person_count)   AS active_people,
         MEASURE(fte_from_allocations)   AS fte,
         MEASURE(average_allocation_pct) AS avg_allocation_pct
  FROM people_catalog.core.people_membership_metric_view
  GROUP BY role_title
  ORDER BY 2 DESC;

-- ---------------------------------------------------------------------------
-- 4. Breakdown by office.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.people_by_office()
RETURNS TABLE(office STRING, active_people BIGINT, fte DOUBLE, avg_allocation_pct DOUBLE)
COMMENT 'Active headcount, FTE, and average allocation % broken down by office (one row per office, largest first).'
RETURN
  SELECT office,
         MEASURE(active_person_count)   AS active_people,
         MEASURE(fte_from_allocations)   AS fte,
         MEASURE(average_allocation_pct) AS avg_allocation_pct
  FROM people_catalog.core.people_membership_metric_view
  GROUP BY office
  ORDER BY 2 DESC;

-- ---------------------------------------------------------------------------
-- 5. Breakdown by employee type.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.people_by_employee_type()
RETURNS TABLE(employee_type STRING, active_people BIGINT, fte DOUBLE, avg_allocation_pct DOUBLE)
COMMENT 'Active headcount, FTE, and average allocation % broken down by employee type (e.g. FTE vs Contractor).'
RETURN
  SELECT employee_type,
         MEASURE(active_person_count)   AS active_people,
         MEASURE(fte_from_allocations)   AS fte,
         MEASURE(average_allocation_pct) AS avg_allocation_pct
  FROM people_catalog.core.people_membership_metric_view
  GROUP BY employee_type
  ORDER BY 2 DESC;

-- ---------------------------------------------------------------------------
-- 6. Person lookup by (partial) name.
-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION people_catalog.core.find_people(
  p_name STRING COMMENT 'Full or partial person name to search for (case-insensitive substring match).'
)
RETURNS TABLE(person_name STRING, role_title STRING, employee_type STRING, region STRING, office STRING, fte DOUBLE)
COMMENT 'Look up active people by full or partial name, returning their role, employee type, region, office, and FTE.'
RETURN
  SELECT person_name, role_title, employee_type, region, office,
         MEASURE(fte_from_allocations) AS fte
  FROM people_catalog.core.people_membership_metric_view
  WHERE lower(person_name) LIKE '%' || lower(p_name) || '%'
  GROUP BY person_name, role_title, employee_type, region, office
  ORDER BY person_name;
