# Entra ID + Foundry IQ → Snowflake MCP (External OAuth)

Auth path: **User signs into Foundry IQ (Entra ID) → Foundry does on-behalf-of (OBO)
to get an access token for the Snowflake resource → sends it as `Authorization: Bearer`
to the Snowflake MCP endpoint → Snowflake External OAuth maps it to a Snowflake user +
role → row-access policy filters the data.** No PATs.

## Entra resource app registration (CREATED)

This is the "Snowflake" API that Foundry requests a token for.

| Item | Value |
|---|---|
| Display name | `Snowflake Finance MCP OAuth Resource` |
| Application (client) ID | `678d4e5a-acb2-44ba-a47a-b1997c06b9b3` |
| Object ID | `e35a1b71-c316-435b-a5a8-0fb115ebed08` |
| Application ID URI (audience) | `api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3` |
| Exposed scope | `session:role-any` |
| Full scope string | `api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3/session:role-any` |
| Access token version | v2 |
| Tenant ID | `7b3b2559-0c78-44e7-8c57-8455603aca36` |
| Service principal | created |

These values are already baked into `external-oauth-setup.sql`.

## What Foundry IQ needs

When you create the MCP tool/connection in Foundry that points at the Snowflake MCP
server, configure it to acquire an Entra token (OBO) with:

- **Resource / audience:** `api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3`
- **Scope:** `api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3/session:role-any`
- **Endpoint (Bearer target):**
  `https://jsiwpbu-kk09146.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server`

### Foundry "OAuth Identity Passthrough" tool config (COMPLETED)
Add Tools → Custom → Model Context Protocol → Authentication = **OAuth Identity Passthrough**:

| Field | Value |
|---|---|
| Name | `SnowFlakeMCPSserver` |
| Remote MCP Server endpoint | `https://jsiwpbu-kk09146.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server` |
| Client ID | `3419b536-35cd-4e1d-801b-07eb9a6fe5e2` (OAuth client app) |
| Client secret | in `.env` → `FOUNDRY_OAUTH_CLIENT_SECRET` |
| Token URL | `https://login.microsoftonline.com/7b3b2559-0c78-44e7-8c57-8455603aca36/oauth2/v2.0/token` |
| Auth URL | `https://login.microsoftonline.com/7b3b2559-0c78-44e7-8c57-8455603aca36/oauth2/v2.0/authorize` |
| Refresh URL | (same as Token URL) |
| Scopes | `api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3/session:role-any offline_access` |

**OAuth client app** `Foundry Snowflake MCP Agent (OBO client)`:
- appId `3419b536-35cd-4e1d-801b-07eb9a6fe5e2`, client secret (2y) in `.env`
- delegated permission to `session:role-any` (admin-consented)
- redirect URI `https://global.consent.azure-apim.net/redirect/c6125312fa3d4d139129708f793b091a`

Foundry project managed identity (for reference): `mmz-ai-foundry-eastus2/projects/Project001`,
appId `dcbfc5f5-be3a-4a27-bd14-51a5abe71fc7` (app-only; NOT used for per-user OBO).

## Snowflake side

Run `external-oauth-setup.sql` (ACCOUNTADMIN). It creates the
`finance_entra_oauth` External OAuth integration and shows how to map each user.

### The two identity rules that make RLS work
1. Create a **dedicated Snowflake user whose `LOGIN_NAME` equals the Entra `upn`**
   (e.g. user `FOUNDRY_ADMIN`, login_name `admin@MngEnvMCAP272547.onmicrosoft.com`).
   Dedicated users keep a clean 1:1 identity and never touch anyone's real
   corporate login/email.
2. **Each user's `DEFAULT_ROLE` = their region role** (and grant only that one finance
   role). With `ANY_ROLE_MODE = ENABLE`, the session can assume any role the user is
   *granted* — and each user is granted only their region role — so `CELL_ACCESS_RAP`
   filters to their region.

Already created: `FOUNDRY_ADMIN` (login_name = the Entra admin upn) → `FINANCE_BRAIN_RO`
(all regions).

## Verify end-to-end
Once Foundry sends a real token, confirm the mapping in Snowflake:
```sql
SELECT SYSTEM$VERIFY_EXTERNAL_OAUTH_TOKEN('<paste-entra-access-token>');
```
It returns the resolved user/role, or the reason the token was rejected.

## ✅ Verified working (identity plumbing)
Minted a real Entra user token (`az account get-access-token --scope
"api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3/session:role-any"`) and called the Snowflake
SQL API with `X-Snowflake-Authorization-Token-Type: OAUTH`:

| Check | Result |
|-------|--------|
| `CURRENT_USER()` | `FOUNDRY_ADMIN` |
| `CURRENT_ROLE()` | `FINANCE_BRAIN_RO` |
| Regions visible (full-access role) | **5** (APAC, EMEA, Global, LATAM, North America) |

### Two integration settings that were required to get here
- **`EXTERNAL_OAUTH_AUDIENCE_LIST` must include the bare app GUID**, not just the
  `api://…` URI. Entra **v2** tokens set `aud` = the resource app's GUID. Missing it →
  `390303 Invalid OAuth access token`.
- **`EXTERNAL_OAUTH_ANY_ROLE_MODE = ENABLE`** (not `DISABLE`). The `session:role-any`
  scope is filtered out under `DISABLE`, and even the DEFAULT_ROLE fails to resolve →
  `390317`. `ENABLE` is safe because each user is only granted their region role.

### ✅ Verified end-to-end through the MCP endpoint (paid account `jsiwpbu-kk09146`)
On the new paid account the full OBO path was validated with a **real Entra user token**
(no PAT): `az account get-access-token --resource api://678d4e5a-...` →
`SYSTEM$VERIFY_EXTERNAL_OAUTH_TOKEN` returned **Passed** →
MCP `tools/call` with `Authorization: Bearer <entra token>` returned live data for all 5
regions (mapped to `FOUNDRY_ADMIN` → `FINANCE_BRAIN_RO`). The old `399504` trial block is
gone.
