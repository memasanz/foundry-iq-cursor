-- =============================================================================
-- Network policy required for Programmatic Access Tokens (PATs).
-- Snowflake requires a network policy on the user or account before a PAT can
-- be created or used. Run as ACCOUNTADMIN.
--
-- IMPORTANT: A user network policy restricts ALL logins for that user (including
-- password / Snowsight) to the allowed IPs. Keep your real client IPs here or you
-- can be locked out. Update ALLOWED_IP_LIST whenever your egress IP changes.
-- =============================================================================

USE ROLE ACCOUNTADMIN;

CREATE NETWORK POLICY IF NOT EXISTS finance_pat_policy
  ALLOWED_IP_LIST = ('73.5.187.222')   -- <-- replace/extend with your real client IP(s)
  COMMENT = 'Allow Megan client IP(s) for PAT / MCP access';

-- Re-apply the IP list after edits:
-- ALTER NETWORK POLICY finance_pat_policy SET ALLOWED_IP_LIST = ('73.5.187.222','<another-ip>');

ALTER USER "MEGAN.MASANZ" SET NETWORK_POLICY = finance_pat_policy;

-- To detach (removes the restriction, but also disables PAT usage):
-- ALTER USER "MEGAN.MASANZ" UNSET NETWORK_POLICY;
