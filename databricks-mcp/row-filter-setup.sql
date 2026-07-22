-- =============================================================================
-- Per-user row-level security for people_catalog  (Unity Catalog row filters)
-- Mirrors ../snowflake-mcp/rls-setup.sql, keyed on current_user() (Entra upn).
--
-- Design notes (learned the hard way):
--  * All MCP tools (uc-functions.sql) query people_membership_metric_view, which is
--    bridge_person_cell_assignment LEFT JOIN dim_person on person_id. Both measures
--    (headcount = COUNT DISTINCT person, FTE = SUM allocation) are driven by the
--    BRIDGE rows, so filtering the bridge fully scopes every tool with no leakage.
--  * We deliberately DO NOT put a row filter on dim_person: a bridge filter that
--    reads a *filtered* dim_person raises UNSUPPORTED_NESTED_ROW_OR_COLUMN_ACCESS_POLICY.
--    dim_person stays unfiltered so the bridge filter can look up each person's region.
--  * RLS objects live in a separate schema people_catalog.security so the managed
--    MCP server (which exposes functions in people_catalog.core) does NOT surface the
--    filter function as a bogus "tool".
--
-- A user with NO row in the map sees NOTHING. Deploy:
--   python deploy_functions.py --file row-filter-setup.sql
-- =============================================================================

USE CATALOG people_catalog;

-- 0. Remove any earlier attempt so re-runs are clean (order matters: drop the filter
--    binding before dropping the function it points to).
ALTER TABLE people_catalog.core.dim_person DROP ROW FILTER;
DROP FUNCTION IF EXISTS people_catalog.core.region_row_filter;
DROP FUNCTION IF EXISTS people_catalog.core.region_row_filter_by_person;

-- 1. Dedicated security schema for the RLS map + filter function.
CREATE SCHEMA IF NOT EXISTS people_catalog.security
  COMMENT 'Row-level-security objects (access map + row filters) for people_catalog. Not exposed via MCP.';

-- 2. Mapping table: principal (lower-case Entra upn / Databricks user) -> region.
CREATE TABLE IF NOT EXISTS people_catalog.security.region_access_map (
  principal STRING NOT NULL COMMENT 'Databricks user (current_user()), lower-case. Same as Entra upn.',
  region    STRING NOT NULL COMMENT "Region the principal may see, or '*' for all regions."
)
COMMENT 'Per-user region access for the people row filter. Definer-rights lookup inside the filter.';

-- The filter reads this map; every caller must be able to read it and run the filter.
GRANT SELECT ON TABLE people_catalog.security.region_access_map TO `account users`;

-- 3. Seed full access for the admin BEFORE applying the filter (avoid lock-out).
MERGE INTO people_catalog.security.region_access_map t
USING (SELECT 'admin@mngenvmcap272547.onmicrosoft.com' AS principal, '*' AS region) s
ON lower(t.principal) = lower(s.principal) AND t.region = s.region
WHEN NOT MATCHED THEN INSERT (principal, region) VALUES (s.principal, s.region);

-- 4. Bridge row filter: keep an assignment only if the current user is mapped to the
--    region of that assignment's person. dim_person is UNfiltered, so no nesting.
CREATE OR REPLACE FUNCTION people_catalog.security.region_row_filter_by_person(p_person_id STRING)
RETURNS BOOLEAN
COMMENT 'Row filter for assignment rows: keep only assignments whose person is in a region mapped to the current user (''*'' = all regions).'
RETURN EXISTS (
  SELECT 1
  FROM people_catalog.core.dim_person dp
  JOIN people_catalog.security.region_access_map m
    ON (m.region = '*' OR m.region = dp.region)
  WHERE dp.person_id = p_person_id
    AND lower(m.principal) = lower(current_user())
);

GRANT EXECUTE ON FUNCTION people_catalog.security.region_row_filter_by_person TO `account users`;

-- 5. Apply the filter to the bridge/assignment table. The metric view (and thus every
--    MCP tool) inherits per-user scoping for BOTH headcount and FTE.
ALTER TABLE people_catalog.core.bridge_person_cell_assignment
  SET ROW FILTER people_catalog.security.region_row_filter_by_person ON (person_id);
