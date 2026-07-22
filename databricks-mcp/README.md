# People Analytics — Databricks MCP Server (Unity Catalog Functions)

A **Databricks managed MCP server** exposing the `people_catalog.core` schema. The
"tools" are plain **Unity Catalog SQL functions** that query the metric view
`people_membership_metric_view` with `MEASURE()`. Databricks hosts the MCP endpoint —
there is **no server process to run**, and every function in the schema is auto-exposed
as a deterministic, governed tool.

This mirrors `../snowflake-mcp` (Snowflake Cortex/semantic-view MCP). The end goal is
to ground **both** MCP servers through **one Foundry IQ knowledge base** and query them
from a Foundry agent using **per-user OAuth** (Unity Catalog / Snowflake RLS both apply
to the caller).

## MCP endpoint
```
https://adb-7405606829785771.11.azuredatabricks.net/api/2.0/mcp/functions/people_catalog/core
```

## Tools (the UC functions in `uc-functions.sql`)
| Function | Args | Returns |
|---|---|---|
| `people_metrics` | `p_region`, `p_role`, `p_employee_type`, `p_office` (all optional) | active headcount, FTE, avg allocation % (filtered rollup) |
| `people_by_region` | – | metrics per region |
| `people_by_role` | – | metrics per role/title |
| `people_by_office` | – | metrics per office |
| `people_by_employee_type` | – | metrics per employee type |
| `find_people` | `p_name` | person-level rows (role, type, region, office, FTE) |

The function `COMMENT` becomes the MCP tool description; parameter `COMMENT`s become the
argument descriptions — keep them specific so the agent calls the right tool.

## Metric view (from Catalog Explorer)
| | |
|---|---|
| Metric view | `people_catalog.core.people_membership_metric_view` |
| Measures | `active_person_count`, `fte_from_allocations`, `average_allocation_pct` |
| Dimensions | `cell_id`, `person_name`, `role_title`, `employee_type`, `region`, `office` |
| Built-in filter | `assignment_status = 'Active'` |
| SQL Warehouse | `MMX-SQL-Warehouse` (Serverless, 2XS) |
| Workspace | `adb-7405606829785771.11.azuredatabricks.net` |

## Setup

### 1. Credentials (`../.env`)
```
DATABRICKS_HOST=https://adb-7405606829785771.11.azuredatabricks.net
DATABRICKS_TOKEN=<workspace PAT>          # Settings > Developer > Access tokens
# optional:
DATABRICKS_WAREHOUSE_NAME=MMX-SQL-Warehouse
```

### 2. Verify the metric view schema
```powershell
python inspect_view.py
```
Confirms the exact measure/dimension names and that `MEASURE()` returns rows. Adjust
`uc-functions.sql` if any name differs.

### 3. Deploy the functions
```powershell
python deploy_functions.py
```
Runs every statement in `uc-functions.sql` against the warehouse via the Statement
Execution API. On success the functions immediately appear on the MCP endpoint.

### 4. Test the MCP endpoint
```powershell
python test_mcp.py                    # initialize + tools/list
python test_mcp.py people_by_region   # call a tool
python test_mcp.py people_metrics p_region=EMEA
```

### 5. Wire an MCP client
See `mcp-client-config.json` (Copilot CLI / Cursor / Claude) — drop in a PAT.

## Governance / per-user OAuth
The managed MCP server enforces **Unity Catalog permissions of the calling identity**.
- **PAT** → runs as that token's user (quick start / testing).
- **OAuth (Foundry IQ / agents)** → the caller's own Databricks identity, so UC grants
  and row/column masks apply per user — the Databricks equivalent of the Snowflake
  per-role RLS demonstrated in `../snowflake-mcp`.

### Per-user row-level security (`row-filter-setup.sql`) — DEPLOYED & VERIFIED
Keyed on `current_user()` (the Entra upn), mirroring Snowflake's `CELL_ACCESS_MAP`:
- `people_catalog.security.region_access_map(principal, region)` — one row per user;
  `region = '*'` means all regions. A user absent from the map sees **nothing**.
- `people_catalog.security.region_row_filter_by_person(person_id)` — a UC row filter
  applied to **`bridge_person_cell_assignment`** (the assignment/fact table).

Why the bridge and not `dim_person`: every MCP tool reads the metric view
(`bridge LEFT JOIN dim_person`), and both measures — headcount (`COUNT DISTINCT person`)
and FTE (`SUM allocation`) — are driven by bridge rows. Filtering only `dim_person`
leaves non-visible FTE leaking into a `null`-region bucket. Filtering the bridge scopes
both cleanly. `dim_person` is intentionally left **unfiltered** so the bridge filter can
look up each person's region without hitting
`UNSUPPORTED_NESTED_ROW_OR_COLUMN_ACCESS_POLICY` (UC forbids a filter that reads another
filtered table). RLS objects live in a separate `security` schema so the managed MCP
server (which exposes `core` functions) doesn't surface the filter as a bogus tool.

Requires **metastore-admin / ownership** on the tables to run `ALTER TABLE ... SET ROW
FILTER`. Prove scoping: `python deploy_functions.py --file _scope_apac.sql` then
`python test_mcp.py people_by_region` (returns APAC only, no leak); revert with
`_scope_reset.sql`.

## Foundry integration
### 1. Direct agent tool — DEPLOYED & WIRING-VERIFIED (`Contoso-agent-databricks-oauth`)
The Databricks managed MCP endpoint is attached directly as an `mcp` tool on a Foundry
agent with **OAuth Identity Passthrough**, so each end user's own Databricks identity is
used and the UC row filter (RLS) applies per user — the same pattern as the working
Snowflake `Contoso-agent-snowflake-oauth`.

**Key insight — no APIM needed for Databricks.** Foundry blocks passing a *Microsoft-audience*
token to a custom MCP endpoint **only for _managed_ OAuth** ("Cannot pass Microsoft token to
untrusted MCP endpoint"). With **_custom_ OAuth** (your own Entra app registration) it is
allowed, so we pass an Azure Databricks token (`aud = 2ff814a6-…`) straight to the workspace
MCP endpoint. Databricks accepts the Azure AD token natively — no User-Agent / APIM proxy
(unlike Snowflake, which only needed APIM to inject a `User-Agent`).

Setup (all done on project `mckfoundryiq-proj`):
- **Entra app** `3419b536-…` (`FOUNDRY_OAUTH_CLIENT_ID`) — added delegated permission
  **Azure Databricks `user_impersonation`** (`2ff814a6-…/739272be-e143-11e8-9f32-f2801f1b9fd1`).
- **Connection** `DatabricksPeopleMCP` — RemoteTool / OAuth2 / custom MCP; target = the MCP
  endpoint; created in the Foundry portal (Custom → MCP → OAuth Identity Passthrough → Custom
  OAuth) with Entra auth/token/refresh URLs and scope
  `2ff814a6-…/user_impersonation offline_access`.
- **Redirect URI** from the connection registered on the app.
- **Agent** `Contoso-agent-databricks-oauth` (`gpt-5.4-mini`) with tool
  `{type:mcp, project_connection_id:DatabricksPeopleMCP, server_url:<endpoint>, require_approval:never}`.

Verified headlessly (`_invoke_agent.py`): the agent reached `mcp_list_tools` then emitted an
`oauth_consent_request` consent link. Final interactive step: open the agent in the portal,
sign in / consent once, ask *"How many active people by region?"* → answer scoped to your
mapped regions.

### 2. Knowledge source + KB — DEPLOYED & VERIFIED (`create_kb.py`)
`create_kb.py` creates a PAT-authenticated `mcpServer` knowledge source
`databricks-people-mcp-pat-ks` (storedHeaders = `Authorization: Bearer <DATABRICKS_TOKEN>`
+ `User-Agent`) and a knowledge base `people-knowledge-base-pat` (model config copied from
`finance-knowledge-base`), then runs a portal-style `retrieve` → **200**, returning
headcount/FTE by region. This is the **portal-usable / shared-identity** KB (runs as the
PAT's user = admin → all regions), analogous to the Snowflake `finance-knowledge-base-pat`.
Notes: an mcpServer KS allows **max 5 tools**, so `find_people` is omitted (the 5 aggregate
tools are included); the Databricks MCP tool names are `people_catalog__core__<function>`.

### 3. Unified KB + per-user OAuth — DEPLOYED & VERIFIED
Two complementary deliverables give "both MCP servers, one place":

**(a) Unified PAT knowledge base** (`create_unified_kb.py`) — one KB
`people-and-finance-kb-pat` with **both** knowledge sources
(`snowflake-finance-mcp-pat-ks` + `databricks-people-mcp-pat-ks`). A single cross-source
`retrieve` ("revenue **and** headcount by region") returned **200**, pulling
`Query_Semantic_Model` (Snowflake) *and* `people_by_region` (Databricks) in one answer.
Portal-usable, shared identity (each source runs as its own PAT).

**(b) Unified per-user OAuth agent** (`Contoso-agent-unified-oauth`) — one agent with
**both MCP servers attached as direct `mcp` tools** (`snowflake_finance` via
`SnowFlakeMCPSserver`, `databricks_people` via `DatabricksPeopleMCP`), each with OAuth
Identity Passthrough. Verified live via the Responses API: the agent listed tools from
both servers, called both with the signed-in user's identity, and returned a combined
revenue-and-headcount-by-region table. **This is the true per-user-RLS path** — each
server enforces its own per-user scoping (Snowflake role / Databricks row filter).

**Why two direct tools instead of one KB for the OAuth path:** a KB's `foundryConnection`
knowledge sources would need **two different token audiences** (Snowflake `api://678d4e5a…`
vs Azure Databricks `2ff814a6…`) fetched non-interactively, which hits the open Foundry
audience bug (`microsoft-foundry#63`). Attaching each MCP server as its own direct tool
with custom-OAuth passthrough sidesteps the broker entirely and works interactively.

## Files
| File | Purpose |
|---|---|
| `uc-functions.sql` | The UC SQL functions = the MCP tools |
| `deploy_functions.py` | Deploy a .sql file via the Statement Execution API |
| `row-filter-setup.sql` | Per-user UC row filter (RLS) on the bridge table |
| `create_kb.py` | Create the Databricks PAT knowledge source + KB |
| `create_unified_kb.py` | Create the unified KB (Snowflake + Databricks sources) |
| `inspect_view.py` | Confirm metric-view measure/dimension names before deploy |
| `inspect_governance.py` | Inspect grants / row filters / masks |
| `q.py` | Ad-hoc query helper: `python q.py "SELECT ..."` |
| `test_mcp.py` | MCP client: initialize + tools/list + tools/call |
| `_scope_apac.sql` / `_scope_reset.sql` | Toggle admin RLS scope (APAC-only / all) to demo the row filter |
| `_invoke_agent.py` | Headless Responses-API check that an agent lists tools / reaches consent |
| `mcp-client-config.json` | Client config snippets (Copilot CLI / Cursor / Claude) |

## Foundry objects (project `mckfoundryiq-proj`)
| Object | Name |
|---|---|
| Connection (custom OAuth MCP) | `DatabricksPeopleMCP` |
| Agent — Databricks only, per-user OAuth | `Contoso-agent-databricks-oauth` |
| Agent — unified (both servers), per-user OAuth | `Contoso-agent-unified-oauth` |
| Knowledge source (PAT) | `databricks-people-mcp-pat-ks` |
| Knowledge base (PAT) | `people-knowledge-base-pat` |
| Unified knowledge base (PAT) | `people-and-finance-kb-pat` |
