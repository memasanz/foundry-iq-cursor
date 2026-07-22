# Contoso IQ — per-user unified knowledge base (fully observable)

A single **Azure AI Search knowledge base** (`people-finance-work-kb-oauth`) that grounds a
Foundry agent (and Cursor) on **three sources, each scoped to the signed-in user (per-user
OAuth)** — and where **every hop is logged** in Application Insights.

![Team performance dashboard — cross-source finance + people answer rendered in a canvas](docs/images/team-performance-dashboard.png)

| Source | Data | Per-user enforcement |
|---|---|---|
| ❄️ **Snowflake** | finance — revenue, pipeline, bookings, margin | External OAuth → role-based **RLS** |
| 🧱 **Databricks** | people — headcount, FTE, allocation, roles | Unity Catalog **row filters** |
| 📧 **Work IQ (M365)** | your Microsoft 365 email, files, profile | Microsoft Graph **OBO** |

## What you can ask (cross-source)

The value is questions that **no single source can answer** — the KB fans out to Snowflake,
Databricks, and your M365 in one turn, then combines the results, all scoped to *you*.

**💰 Finance × People (Snowflake + Databricks)**
- *"What's revenue **per head** by region, and which region has the best margin-to-FTE ratio?"*
- *"Show pipeline vs. headcount by region — where are we over/under-staffed relative to bookings?"*
- *"Which regions grew revenue but shrank FTE allocation last quarter?"*

**📊 Finance × People × M365 (all three)**
- *"Summarize APAC for me: revenue, headcount, and pull the latest deck about it from my email/files."*
- *"Prep me for my next leadership meeting — regional bookings, team allocation, and any related M365 docs I've received."*
- *"Draft a status note: how did EMEA perform on revenue and margin, who's staffed there, and cite the source email."*

**🪪 Persona / RLS-aware (same question, different answer)**
- *"Revenue and headcount by region"* — run it, then `python foundry-iq/set_persona.py apac` and
  run it again: the **APAC Managing Partner** sees only APAC; the **Global COO** sees all five regions.
- *"What am I allowed to see?"* — the answer reflects the signed-in user's Snowflake role + Databricks
  region map, not a hard-coded scope.

> Every one of these logs three hops (`/ukb` + `/snowflake` + `/databricks`) in App Insights, and
> respects per-user RLS on both data sources plus your own M365 mailbox via Graph.

## Setup — start here

**[`foundry-iq/setup_observable_kb.ipynb`](foundry-iq/setup_observable_kb.ipynb)** is the
canonical, end-to-end walkthrough. Run it top-to-bottom (every cell is idempotent). It configures
the **app registration**, **APIM** (proxies + OBO broker + MI role grant), the **knowledge
sources + unified KB**, the **Foundry connection + agent**, and **Cursor**.

> The notebook assumes the Snowflake & Databricks MCP backends, the `mmz-apim-std` gateway,
> `mmz-ai-search`, `Project001`, and the base Entra OBO app already exist — their setup lives in
> [`snowflake-mcp/`](snowflake-mcp), [`databricks-mcp/`](databricks-mcp), and [`infra/`](infra).

## Architecture — "APIM-2x" (every source hop is logged)

Each MCP source is routed through **APIM twice**: once at the front door (`/ukb`, where the OBO
token-swap happens) and again per data source (`/snowflake`, `/databricks` proxies). A single KB
query therefore produces three logged hops.

```mermaid
flowchart TB
    subgraph Clients["Front doors (both run as YOU)"]
        Cursor["Cursor — stdio MCP bridge<br/>cursor_kb_bridge_mmz.py"]
        Agent["Foundry agent<br/>Contoso-agent-kb3-mmz (single KB tool)"]
    end

    subgraph Conn["Foundry connection"]
        UKB["UnifiedKBOAuthMMZ<br/>custom-OAuth passthrough<br/>aud = api://&lt;OBO app&gt;"]
    end

    subgraph APIM["APIM /ukb  (the OAuth unlock — logged)"]
        OBO["OBO token-swap policy<br/>1 user token → 3 audiences<br/>+ inject per-source headers"]
    end

    subgraph Search["Azure AI Search KB /mcp"]
        KB["people-finance-work-kb-oauth<br/>routes 1 source per retrieve"]
    end

    subgraph Proxies["APIM proxies (logged)"]
        PS["/snowflake"]
        PD["/databricks"]
    end

    subgraph Sources["Per-user data sources"]
        SF["Snowflake — role-based RLS"]
        DBX["Databricks — UC row filters"]
        WIQ["Work IQ / M365 — Graph OBO"]
    end

    Cursor -->|"1 middle-tier token"| OBO
    Agent -->|"1 middle-tier token"| UKB --> OBO
    OBO --> KB
    KB -->|"Snowflake token (control headers)"| PS --> SF
    KB -->|"Databricks token (control headers)"| PD --> DBX
    KB -->|"x-ms-query-source-authorization"| WIQ
```

## The core problem & the unlock

An agent MCP tool carries **one** `Authorization` header = **one** audience. A 3-source per-user
KB needs **three** different per-user audiences. The **OBO (on-behalf-of) token-swap in APIM**
turns one incoming user token into three downstream tokens (Snowflake, Databricks, Search) and
injects each source's control headers. **That is the whole trick.**

## Deployment (this environment)

| Component | Value |
|---|---|
| Gateway | `mmz-apim-std` (StandardV2, `mmz-mcp-rg`, eastus2) — App Insights `apim-app-insights` |
| Search | `mmz-ai-search` (`mmz-ai-eastus2-rg`) |
| Foundry | `mmz-ai-foundry-eastus2` / **Project001** |
| Knowledge base | `people-finance-work-kb-oauth` |
| Connection / Agent | `UnifiedKBOAuthMMZ` / `Contoso-agent-kb3-mmz` |
| OBO app | client id/secret in the repo-root `.env` (`FOUNDRY_OAUTH_CLIENT_ID` / `_SECRET`) |

## Per-source header contract (injected by the `/ukb` policy)

| Source | Knowledge source | Headers injected |
|---|---|---|
| Snowflake | `snowflake-finance-mcp-ks` | `Authorization: Bearer <snow OBO>`, `X-Snowflake-Authorization-Token-Type: OAUTH`, `User-Agent` |
| Databricks | `databricks-people-mcp-ks` | `Authorization: Bearer <dbx OBO>`, `User-Agent` |
| Work IQ | `workiq-m365-ks` | `x-ms-query-source-authorization: <search token>` (raw, no `Bearer`) |

## Changing a user's data scope (per-user RLS)

Both sources enforce row-level security keyed on the **signed-in principal**, so you demo RLS by
re-mapping a user's region — no code or KB changes needed. Re-run a query after each change to see
the result shift.

### 🎬 One-command persona switch (the demo)

[`foundry-iq/set_persona.py`](foundry-iq/set_persona.py) flips **all three** at once for the demo
identity, so the *same* signed-in user sees a different slice:

```bash
python set_persona.py apac      # Managing Partner, APAC → sees ONLY APAC
python set_persona.py global    # Chief Operating Officer → sees ALL regions
```

| Layer | `apac` | `global` | How |
|---|---|---|---|
| ❄️ Snowflake | `FINANCE_APAC_RO` | `FINANCE_BRAIN_RO` | sets `FOUNDRY_ADMIN` default role (headless `persona_svc` key-pair conn) |
| 🧱 Databricks | region `'APAC'` | region `'*'` | rewrites `region_access_map` row (Databricks SDK) |
| 🪪 Entra | *Managing Partner, APAC* | *Chief Operating Officer* | PATCHes `jobTitle` via `az rest` (Graph) |

Flags: `--skip-snowflake` / `--skip-databricks` / `--skip-entra`, `--passcode <TOTP>`. Snowflake
needs the one-time [`snowflake-mcp/create-persona-svc-user.sql`](snowflake-mcp/create-persona-svc-user.sql);
Entra needs a user-write role (e.g. User Administrator). Then ask *"revenue and headcount by
region"* — APAC sees one region, Global sees all five. (Entra title takes a few minutes to reach Work IQ.)

### Underlying per-source scripts (manual)

**🧱 Databricks** — the UC row filter reads `people_catalog.security.region_access_map`
(principal → region, or `'*'` for all). Change one row and the next query is re-scoped:

```sql
-- Scope a user to APAC only  (databricks-mcp/_scope_apac.sql)
MERGE INTO people_catalog.security.region_access_map t
USING (SELECT 'admin@your-tenant.onmicrosoft.com' AS principal) s
  ON lower(t.principal) = lower(s.principal)
WHEN MATCHED THEN UPDATE SET region = 'APAC';

-- Reset back to full access  (databricks-mcp/_scope_reset.sql)  → region = '*'
```

Scripts: [`_scope_apac.sql`](databricks-mcp/_scope_apac.sql) · [`_scope_reset.sql`](databricks-mcp/_scope_reset.sql).
Filter + mapping table live in [`row-filter-setup.sql`](databricks-mcp/row-filter-setup.sql) (altering the row filter needs **metastore-admin**).

**❄️ Snowflake** — scopes by **role**. Grant a different `FINANCE_<REGION>_RO` role and mint a PAT
restricted to it (full walkthrough in [`snowflake-mcp/onboard-user.sql`](snowflake-mcp/onboard-user.sql)):

```sql
-- PART A — as ACCOUNTADMIN: give the user their region role
GRANT ROLE FINANCE_APAC_RO TO USER "<USER>";

-- PART B — as the user: mint a PAT locked to that role
ALTER USER "<USER>" ADD PROGRAMMATIC ACCESS TOKEN finance_mcp_pat
  ROLE_RESTRICTION = 'FINANCE_APAC_RO' DAYS_TO_EXPIRY = 90;
```

| Role | Scope |
|---|---|
| `FINANCE_BRAIN_RO` | all regions (full access) |
| `FINANCE_APAC_RO` / `EMEA` / `GLOBAL` / `LATAM` / `NA_RO` | that region only |

Roles, cell→region access map, and RLS policy are defined in [`snowflake-mcp/rls-setup.sql`](snowflake-mcp/rls-setup.sql).
To *re-scope* an existing user: grant the new role, revoke the old (`REVOKE ROLE <old> FROM USER "<USER>"`), and re-mint the PAT with the matching `ROLE_RESTRICTION`.

> 🪪 **Work IQ (M365)** has no role to change — it's always the signed-in user's own mailbox/files via Microsoft Graph OBO; `set_persona.py` only nudges the **jobTitle** so answers are framed through that lens.

## Repository layout

| Path | What |
|---|---|
| [`foundry-iq/`](foundry-iq) | The setup notebook, unified-KB / agent scripts, and the Cursor bridge. **See its [README](foundry-iq/README.md).** |
| [`snowflake-mcp/`](snowflake-mcp) | Snowflake Finance MCP server, RLS, External OAuth setup. |
| [`databricks-mcp/`](databricks-mcp) | Databricks People UC-Functions MCP server + row filters. |
| [`infra/`](infra) | Bicep for AI Search / model / APIM proxy, and the APIM observability + `/ukb` scripts. |

## Using it

### Cursor
1. `az login` as your user (Work IQ resolves your mailbox via *your* identity).
2. Wire [`foundry-iq/cursor_kb_bridge_mmz.py`](foundry-iq/cursor_kb_bridge_mmz.py) into the
   **global** `%USERPROFILE%\.cursor\mcp.json` — ⚠️ **Cursor reads the global file, not the
   workspace `.cursor/mcp.json`.** (See the notebook's final section for the exact JSON.)
3. Fully **quit and reopen Cursor** (it caches MCP servers; `args` changes don't hot-reload).
4. Ask e.g. *"what are my recent emails and revenue by region?"*

### Foundry agent
1. Open `Contoso-agent-kb3-mmz` in the Project001 portal and **consent once** to `UnifiedKBOAuthMMZ`.
2. Ask e.g. *"revenue, headcount, and my recent Microsoft 365 docs by region."*
   The agent calls the KB once per source and combines the answers.

## Observability recap

Every MCP hop is visible in `apim-app-insights` (StandardV2 App Insights, ~3–5 min ingestion lag):

| Hop | Call | Logged |
|---|---|---|
| 1 | client → `APIM /ukb` (1 user token → 3 OBO tokens) | ✅ `POST /ukb` |
| 2 | Search KB → `APIM /snowflake` → Snowflake | ✅ `POST /snowflake` |
| 2 | Search KB → `APIM /databricks` → Databricks | ✅ `POST /databricks` |
| — | Search KB → Graph (Work IQ, internal) | ⛔ not proxied |

```kql
requests
| where timestamp > ago(1h)
| project timestamp, name, resultCode, url
| order by timestamp desc
```
