-- =============================================================================
-- Snowflake External OAuth integration for Microsoft Entra ID (Foundry IQ / OBO)
-- Run as ACCOUNTADMIN.
--
-- Lets Snowflake accept Entra-issued access tokens (from Foundry IQ's on-behalf-of
-- flow) instead of PATs, and maps each token to a Snowflake user + role so the
-- existing row-access policy (CELL_ACCESS_RAP) enforces per-user RLS.
--
-- Values below are already filled in from the Entra app registration created for
-- this tenant:
--   Tenant ID         : 7b3b2559-0c78-44e7-8c57-8455603aca36
--   Resource app (aud): api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3
--   Exposed scope     : session:role-any
--   Token version     : v2  (issuer = login.microsoftonline.com/<tenant>/v2.0)
-- =============================================================================

USE ROLE ACCOUNTADMIN;

CREATE OR REPLACE SECURITY INTEGRATION finance_entra_oauth
  TYPE = EXTERNAL_OAUTH
  ENABLED = TRUE
  EXTERNAL_OAUTH_TYPE = AZURE
  EXTERNAL_OAUTH_ISSUER = 'https://login.microsoftonline.com/7b3b2559-0c78-44e7-8c57-8455603aca36/v2.0'
  EXTERNAL_OAUTH_JWS_KEYS_URL = 'https://login.microsoftonline.com/7b3b2559-0c78-44e7-8c57-8455603aca36/discovery/v2.0/keys'
  -- Entra v2 access tokens set `aud` to the resource app's GUID, NOT the api:// URI,
  -- so BOTH forms must be listed or Snowflake rejects the token (error 390303).
  EXTERNAL_OAUTH_AUDIENCE_LIST = ('api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3', '678d4e5a-acb2-44ba-a47a-b1997c06b9b3')
  -- Which claim in the Entra token identifies the person:
  EXTERNAL_OAUTH_TOKEN_USER_MAPPING_CLAIM = 'upn'
  -- Which Snowflake user attribute that claim must match:
  EXTERNAL_OAUTH_SNOWFLAKE_USER_MAPPING_ATTRIBUTE = 'login_name'
  -- ENABLE => the token's `session:role-any` scope lets the session assume any role
  -- the mapped user is GRANTED. Each user is only granted their own region role, so
  -- RLS is still enforced. (DISABLE filters the scope out and even the DEFAULT_ROLE
  -- fails to resolve => error 390317; ENABLE is required with the role-any scope.)
  EXTERNAL_OAUTH_ANY_ROLE_MODE = 'ENABLE';

-- Inspect / confirm
DESC SECURITY INTEGRATION finance_entra_oauth;

-- ---------------------------------------------------------------------------
-- Map a person: create a DEDICATED Snowflake user whose LOGIN_NAME equals the
-- Entra 'upn', with DEFAULT_ROLE = their region role (RLS keys on CURRENT_ROLE()).
-- A dedicated user keeps a clean 1:1 identity and never touches anyone's real
-- corporate login/email. Grant exactly ONE finance role per user so they cannot
-- escalate scope. These users are OAuth-only (no password).
-- ---------------------------------------------------------------------------

-- Example: the Entra admin identity -> full access (all regions).  [CREATED]
CREATE USER IF NOT EXISTS FOUNDRY_ADMIN
  LOGIN_NAME = 'admin@MngEnvMCAP272547.onmicrosoft.com'   -- must equal the Entra upn
  DISPLAY_NAME = 'Foundry Admin (Entra OBO)'
  DEFAULT_ROLE = FINANCE_BRAIN_RO
  DEFAULT_WAREHOUSE = CONTOSO_WH;
GRANT ROLE FINANCE_BRAIN_RO TO USER FOUNDRY_ADMIN;

-- Example: a scoped person (EMEA only)
-- CREATE USER IF NOT EXISTS JANE_DOE
--   LOGIN_NAME = 'jane.doe@yourtenant.onmicrosoft.com'
--   DEFAULT_ROLE = FINANCE_EMEA_RO
--   DEFAULT_WAREHOUSE = CONTOSO_WH;
-- GRANT ROLE FINANCE_EMEA_RO TO USER JANE_DOE;

-- ---------------------------------------------------------------------------
-- (Optional) Verify a token maps correctly once Foundry starts sending them:
--   SELECT SYSTEM$VERIFY_EXTERNAL_OAUTH_TOKEN('<paste-entra-access-token>');
-- Returns the resolved Snowflake user / role or the reason it was rejected.
-- ---------------------------------------------------------------------------
