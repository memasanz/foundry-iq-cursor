# Finance Performance — Snowflake MCP Server

A **native Snowflake MCP Server** exposing the `FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW`
via a single **non-Cortex, deterministic** tool that queries the semantic model with
`SEMANTIC_VIEW()`. No LLM, no Cortex.
Hosted by Snowflake, governed by existing RBAC — no local server process to maintain.

## ✅ STATUS: DEPLOYED & TESTED
- MCP server `FINANCE_DB.CORE.FINANCE_MCP_SERVER` created (ACCOUNTADMIN) with **one tool**:
  - `Query_Semantic_Model` — **GENERIC** (no Cortex/LLM), backed by the `QUERY_SEMANTIC_METRICS` procedure.
- `USAGE` granted to all 6 roles (FINANCE_BRAIN_RO + 5 region roles).
- Non-Cortex RLS verified end-to-end via the **SQL API** (see trial-account note below).
- Network policy `finance_pat_policy` created and attached to user `MEGAN.MASANZ`.
- PAT `finance_mcp_pat` minted (role-restricted to `FINANCE_BRAIN_RO`, 90-day expiry),
  stored locally in the **`SNOWFLAKE_PAT` user environment variable**.
- `tools/list` verified working.

Endpoint:
`https://rezvpii-ni47513.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server`

To wire up a client, put your PAT in `mcp-client-config.json` (see step 4).

## ⚠️ Trial-account limitation (important)

This account is a **Snowflake trial**. Any MCP tool that *executes* SQL is blocked with
`Agent error (code 399504): Access denied for trial accounts`. This affects:
- `SYSTEM_EXECUTE_SQL` (built-in SQL execution tool)
- The custom **`Query_Semantic_Model`** GENERIC procedure tool

`tools/list` works, but you cannot get executed result rows *through the MCP endpoint* on trial.

### Working non-Cortex path on trial: the SQL API + `SEMANTIC_VIEW()`
The **SQL API** (`/api/v2/statements`) is **not** subject to the agent gate, runs the
semantic view deterministically (no LLM), and **honors the same PAT-based RLS**. Verified:

| PAT | Query | Result |
|---|---|---|
| `SNOWFLAKE_PAT` (FINANCE_BRAIN_RO) | `SEMANTIC_VIEW(... DIMENSIONS CELL.REGION METRICS FINANCIALS.TOTAL_REVENUE)` | all **5 regions** |
| `SNOWFLAKE_PAT_EMEA` (FINANCE_EMEA_RO) | same query | **EMEA only** |

```bash
curl -s -X POST https://rezvpii-ni47513.snowflakecomputing.com/api/v2/statements \
  -H "Authorization: Bearer $PAT" \
  -H "X-Snowflake-Authorization-Token-Type: PROGRAMMATIC_ACCESS_TOKEN" \
  -H "Content-Type: application/json" -H "Accept: application/json" \
  -d '{"statement":"SELECT * FROM SEMANTIC_VIEW(FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW DIMENSIONS CELL.REGION METRICS FINANCIALS.TOTAL_REVENUE)","warehouse":"CONTOSO_WH","timeout":60}'
```

On a **non-trial (paid) account**, the `Query_Semantic_Model` GENERIC tool and
`SYSTEM_EXECUTE_SQL` will return rows directly through MCP — no code change needed.

## Account facts (discovered)

| Item | Value |
|---|---|
| Account identifier | `rezvpii-ni47513` (locator `ST68740`, `AZURE_CANADACENTRAL`) |
| Endpoint host | `rezvpii-ni47513.snowflakecomputing.com` |
| Semantic view | `FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW` (owned by ACCOUNTADMIN) |
| Warehouse | `CONTOSO_WH` (X-Small) |
| Runtime role | `FINANCE_BRAIN_RO` — has SELECT on the view + USAGE on `CONTOSO_WH` |
| Your roles | `SYSADMIN`, `FINANCE_BRAIN_RO`, `PUBLIC`, `SNOWFLAKE_LEARNING_ROLE` (no ACCOUNTADMIN) |

## Why an admin step is required

`CREATE MCP SERVER` is not granted to any role you currently hold, and only ACCOUNTADMIN
(the view owner) can read the semantic view to register it as a tool.
An admin runs the create-server script once. After that, everything runs under
`FINANCE_BRAIN_RO` and you can manage/use it yourself.

## Setup steps

### 1. Admin (ACCOUNTADMIN) — create the server
Run **`create-mcp-server-with-generic.sql`** in a Snowsight worksheet (after
`semantic-proc.sql`). It:
- creates `FINANCE_DB.CORE.FINANCE_MCP_SERVER` with the non-Cortex `Query_Semantic_Model` tool, and
- grants `USAGE` on the server to all 6 finance roles.

### 2. You — create a Programmatic Access Token (PAT)
Run **`create-pat.sql`** (as yourself). It mints a PAT restricted to `FINANCE_BRAIN_RO`.
Copy the token value it returns — you cannot retrieve it again.
> Prerequisite: your user/account must have a **network policy** attached, or PAT
> creation/use is blocked (an admin sets this once).

### 3. Test the endpoint
```powershell
$env:SNOWFLAKE_PAT = "<paste-your-PAT>"
.\test-endpoint.ps1
```
You should see the one tool listed: `Query Semantic Model (no Cortex)`.

### 4. Wire up an MCP client
See **`mcp-client-config.json`** — copy the relevant block into your client
(GitHub Copilot CLI, Cursor `mcp.json`, or Claude), replacing the PAT placeholder.

## Onboarding another person

The server and row-access policy already enforce governance, so adding a person is
just: **give them a region role, then they mint a PAT restricted to that role.**
Use **`onboard-user.sql`** as the template. Region roles and what they see:

| Role | Data scope |
|---|---|
| `FINANCE_BRAIN_RO` | ALL regions (full access) |
| `FINANCE_APAC_RO` | APAC only |
| `FINANCE_EMEA_RO` | EMEA only |
| `FINANCE_GLOBAL_RO` | Global only |
| `FINANCE_LATAM_RO` | LATAM only |
| `FINANCE_NA_RO` | North America only |

### Worked example — onboard `JANE.DOE` with EMEA-only access

**Step 1 — Admin (ACCOUNTADMIN):** grant the region role and allow her IP.
```sql
USE ROLE ACCOUNTADMIN;
GRANT ROLE FINANCE_EMEA_RO TO USER "JANE.DOE";

-- Let her PAT through the network policy (add her egress IP):
ALTER NETWORK POLICY finance_pat_policy
  SET ALLOWED_IP_LIST = ('73.5.187.222', '<jane.egress.ip>');

SHOW GRANTS TO USER "JANE.DOE";   -- confirm FINANCE_EMEA_RO is present
```

**Step 2 — Jane (runs as herself):** mint a PAT restricted to that same role.
```sql
ALTER USER "JANE.DOE" ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = 'FINANCE_EMEA_RO'
  DAYS_TO_EXPIRY = 90
  COMMENT = 'PAT for Finance Performance MCP server';
-- Copy token_secret from the result — shown ONLY once.
```

**Step 3 — Jane verifies her scope** (should return EMEA only):
```sql
USE ROLE FINANCE_EMEA_RO;
SELECT * FROM SEMANTIC_VIEW(
  FINANCE_DB.CORE.FINANCE_PERFORMANCE_SEMANTIC_VIEW
  DIMENSIONS CELL.REGION METRICS FINANCIALS.TOTAL_REVENUE
) ORDER BY 1;
-- -> 1 row: EMEA. (A FINANCE_BRAIN_RO user would see all 5 regions.)
```

Jane then drops her token into her own `mcp-client-config.json` pointed at the same
server endpoint. The `ROLE_RESTRICTION` on her PAT **must match** the role granted in
Step 1 — that pairing is what binds her token to EMEA-only data.

## Files
| File | Purpose |
|---|---|
| `create-mcp-server-with-generic.sql` | ACCOUNTADMIN: **current** live server definition (Cortex-free GENERIC tool) + grants (already run) |
| `semantic-proc.sql` | The `QUERY_SEMANTIC_METRICS` procedure behind the tool (already run) |
| `rls-setup.sql` | Row-level security: access map, policy, region roles (already run) |
| `network-policy.sql` | Create/attach the network policy required for PATs (already run) |
| `create-pat.sql` | Create/rotate your Programmatic Access Token |
| `onboard-user.sql` | Onboard a new person: admin grants a region role + they mint a scoped PAT |
| `external-oauth-setup.sql` | Entra ID External OAuth integration (Foundry IQ / OBO instead of PATs) — created |
| `entra-foundry-setup.md` | Entra app-registration facts + Foundry IQ connection checklist |
| `test-endpoint.ps1` | curl the `tools/list` method to verify the server |
| `mcp-client-config.json` | Client configuration snippets (Copilot CLI / Cursor / Claude) |
| `archive/create-mcp-server-admin.sql` | Archived reference: earlier Cortex-based definition (reconstructed; do not run) |
| `archive/create-mcp-server.sql` | Archived reference: original failed SYSADMIN attempt (reconstructed; do not run) |

## Rotating or revoking the PAT
```sql
SHOW PROGRAMMATIC ACCESS TOKENS FOR USER "MEGAN.MASANZ";
ALTER USER "MEGAN.MASANZ" REMOVE PROGRAMMATIC ACCESS TOKEN finance_mcp_pat;  -- revoke
```
Then re-run `create-pat.sql` and update `SNOWFLAKE_PAT` / your client config.

## Local CLI (for admin/testing)
Snowflake CLI is installed in `..\.venv-snow`; connection `contoso` is defined in
`~/.snowflake/config.toml`. Password is read live from the `SNOWFLAKE_PASSWORD` user
env var. Example:
```powershell
$env:SNOWFLAKE_PASSWORD = [Environment]::GetEnvironmentVariable("SNOWFLAKE_PASSWORD","User")
..\.venv-snow\Scripts\snow.exe sql -c contoso -q "SHOW MCP SERVERS IN SCHEMA FINANCE_DB.CORE;"
```
