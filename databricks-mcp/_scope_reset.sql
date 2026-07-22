-- Revert admin to full access ('*'). Undo of _scope_apac.sql.
MERGE INTO people_catalog.security.region_access_map t
USING (SELECT 'admin@mngenvmcap272547.onmicrosoft.com' AS principal) s
ON lower(t.principal) = lower(s.principal)
WHEN MATCHED THEN UPDATE SET region = '*';
