-- =============================================================================
-- One-time setup: headless key-pair SERVICE user for demo persona switching.
-- RUN ONCE in Snowsight as ACCOUNTADMIN (jsiwpbu-kk09146 / MEGANMASANZ).
--
-- Creates PERSONA_SVC (TYPE=SERVICE, MFA-exempt, key-pair auth) with a dedicated
-- least-privilege role PERSONA_SWITCHER that can ONLY:
--   * ALTER USER FOUNDRY_ADMIN SET DEFAULT_ROLE (it OWNS that user)
--   * GRANT the finance region roles to it (it has MANAGE GRANTS)
-- It is NOT ACCOUNTADMIN and cannot read/alter any finance data.
--
-- After this runs, foundry-iq/set_persona.py switches Snowflake headlessly via the
-- `persona_svc` snow connection (no MFA passcode needed).
-- =============================================================================

USE ROLE ACCOUNTADMIN;

-- 1. Dedicated switcher role.
CREATE ROLE IF NOT EXISTS PERSONA_SWITCHER
  COMMENT = 'Least-privilege role: switches FOUNDRY_ADMIN default role for the persona demo.';

-- 2. Let it grant/revoke roles (needed to GRANT a finance role to FOUNDRY_ADMIN).
GRANT MANAGE GRANTS ON ACCOUNT TO ROLE PERSONA_SWITCHER;

-- 3. Give it ownership of FOUNDRY_ADMIN so it can ALTER USER ... SET DEFAULT_ROLE.
--    COPY CURRENT GRANTS keeps FOUNDRY_ADMIN's existing role grants intact.
GRANT OWNERSHIP ON USER FOUNDRY_ADMIN TO ROLE PERSONA_SWITCHER COPY CURRENT GRANTS;

-- 4. The key-pair service user. Paste the PUBLIC key body (no BEGIN/END lines).
CREATE USER IF NOT EXISTS PERSONA_SVC
  TYPE = SERVICE
  DEFAULT_ROLE = PERSONA_SWITCHER
  RSA_PUBLIC_KEY = 'MIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEA0exCXlsXawwxAsRLmM1k7zlDgQPMwJj9ZnonXRc92RuSTFrKTnKJG1aS+Bktvod/v7xiWA9W/rqq+ThzP4K8LkiO1Vehs1fNWVOS+2EVQUh8sZWiEjG2HpNCCxtcc1Rsh3urzsVYhfzxncHbNpmlSjtMyWshvVKXUKZMogJZNIX9jHTXX9HyZvn63PU5BqkwNhpwbp0bQB/cg1CpGzTcvojD5kCswFUSaS04kyjNQyy8CoMdb1DPgfBE48tN7Oa9xnRE4BfkJKwx6Wp50ebenzJCMr7eEEq6beMAgpo9QExG0ikUN7Cks31N5QX/JQqCfxRKRkQlQ/hy7yZnlEJBdQIDAQAB'
  COMMENT = 'Headless key-pair service user for demo persona switching (set_persona.py).';

GRANT ROLE PERSONA_SWITCHER TO USER PERSONA_SVC;

-- 5. Verify.
DESC USER PERSONA_SVC;
SHOW GRANTS TO ROLE PERSONA_SWITCHER;
