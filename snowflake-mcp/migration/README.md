# Migrating the Finance data + MCP server to a new (paid) Snowflake account

This folder is a **complete, portable snapshot** of the finance dataset and the
objects that sit on top of it, so you can stand the whole thing up on a brand-new
**paid (non-trial)** Snowflake account — the one thing that removes the
`399504 Access denied for trial accounts` block on MCP tool execution.

Everything here was generated directly from the source account
(`rezvpii-ni47513`, `FINANCE_DB.CORE`). Data was pulled via the Snowflake SQL API
(the `snow` CLI's JSON/CSV renderers truncated the larger tables).

## What's in the box

| File | Purpose | Rows / objects |
|------|---------|----------------|
| `00_account_setup.sql` | Warehouse `CONTOSO_WH` (XSMALL, 60s auto-suspend), `FINANCE_DB`, schema `CORE`, optional cost cap | — |
| `01_tables.sql` | The 4 base-table structures (RLS policy clause stripped — added later) | DIM_CELL, DIM_PERFORMANCE_DEFINITION, FACT_CELL_FINANCIALS, FACT_CELL_PERFORMANCE_SCORE |
| `02_load_data.sql` | All base-table data as INSERTs (timestamps/dates reconstructed) | **113 rows** (12 / 5 / 48 / 48) |
| `03_views.sql` | 7 regular views + the semantic view that backs the MCP tool | FINANCE_PERFORMANCE_VW, 6× KG_*, FINANCE_PERFORMANCE_SEMANTIC_VIEW |

> `CELL_ACCESS_MAP` is **not** exported — `rls-setup.sql` rebuilds it from
> `DIM_CELL.REGION`, so it always matches the data.

## Run order on the NEW account

Point your `snow` connection (or Snowsight worksheet) at the new account, then run
**in this exact order** as `ACCOUNTADMIN`:

```
migration/00_account_setup.sql          # warehouse + db + schema
migration/01_tables.sql                 # table structures
migration/02_load_data.sql              # the data  (verifies 113 rows at the end)
migration/03_views.sql                  # views + semantic view
../rls-setup.sql                        # roles, row access policy, access map, grants
../semantic-proc.sql                    # QUERY_SEMANTIC_METRICS proc
../create-mcp-server-with-generic.sql   # the MCP server + Query_Semantic_Model tool
```

Then, for Entra / Foundry OBO (only if you're re-wiring identity on the new account):

```
../external-oauth-setup.sql             # External OAuth integration + FOUNDRY_ADMIN user
../onboard-user.sql                     # per-region users, as needed
```

## Things to update for the new account (search-and-replace)

The scripts above reference the OLD account URL/identifiers. On the new account:

- **MCP endpoint / account URL** — the new account has a different locator, e.g.
  `https://<new-account>.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server`.
  Update `../mcp-client-config.json`, `../README.md`, and the Foundry tool config.
- **External OAuth** (`external-oauth-setup.sql`) — the Entra pieces (issuer, JWKS,
  audience `api://678d4e5a-…` + the bare GUID, `upn`→`login_name`,
  `ANY_ROLE_MODE=ENABLE`) are **account-independent** and carry over unchanged. Only
  the Snowflake side (users, integration) is recreated.
- **PATs** — mint fresh PATs on the new account (old ones are account-scoped and won't
  work). See `../onboard-user.sql`.

## Sanity check after loading

```sql
-- full-access role should see all 5 regions
USE ROLE FINANCE_BRAIN_RO;
SELECT REGION, COUNT(*) FROM FINANCE_DB.CORE.DIM_CELL GROUP BY REGION ORDER BY 1;
-- expect: APAC, EMEA, Global, LATAM, North America
```

## Regenerating this snapshot (if the source data changes)

From `snowflake-mcp/migration/`, with the `contoso` connection working:
1. Re-pull table DDL / view DDL / data (SQL API for data — see the commands in the
   session notes), overwriting the `_api_*.json`, `_tables_ddl.json`,
   `_views_ddl.json`, `_semantic_view_ddl.json` files.
2. `python _gen_ddl.py`  → rewrites `01_tables.sql`, `03_views.sql`
3. `python _gen.py`      → rewrites `02_load_data.sql`

The `_*.json` raw exports and `_gen*.py` generators are kept in this folder for
exactly that purpose.
