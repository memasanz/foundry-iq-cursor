# foundry-iq — observable per-user unified knowledge base

This folder wires the **OAuth / APIM / knowledge-base / agent** layer on top of the Snowflake
and Databricks MCP backends (in [`../snowflake-mcp`](../snowflake-mcp) and
[`../databricks-mcp`](../databricks-mcp)).

The result is one **Azure AI Search knowledge base** — `people-finance-work-kb-oauth` — that
grounds a Foundry agent (and Cursor) on **three per-user sources**, with **every hop logged**
in Application Insights via the "APIM-2x" pattern (each MCP source routed through APIM twice).

| Source | Data | Per-user enforcement |
|---|---|---|
| ❄️ Snowflake | finance — revenue, pipeline, bookings, margin | External OAuth → role-based RLS |
| 🧱 Databricks | people — headcount, FTE, allocation, roles | Unity Catalog row filters |
| 📧 Work IQ (M365) | your email, files, meetings, activity | Microsoft Graph OBO |

## Start here → the setup notebook

**[`setup_observable_kb.ipynb`](setup_observable_kb.ipynb)** is the canonical, end-to-end
walkthrough. Run it top-to-bottom (every cell is idempotent). It configures:

1. **App registration** — exposed `user_impersonation` scope, 3 delegated permissions, redirect URI.
2. **APIM** (`mmz-apim-std`) — named values, `/snowflake` + `/databricks` proxies, the `/ukb` OBO
   broker policy, and the managed-identity role grant on Search.
3. **Knowledge sources + unified KB** on `mmz-ai-search`.
4. **Foundry connection + agent** in `mmz-ai-foundry-eastus2` / Project001.
5. **Cursor** wiring.

> Prereqs the notebook assumes already exist (it does **not** create them): the Snowflake &
> Databricks MCP servers, the `mmz-apim-std` gateway, `mmz-ai-search`, Project001, and the base
> Entra OBO app (client id/secret in the repo-root `.env`).

## The individual scripts (what the notebook automates)

| File | Purpose |
|---|---|
| [`create_mmz_ukb.py`](create_mmz_ukb.py) | Create the 3 knowledge sources + unified KB on `mmz-ai-search`. |
| [`create_mmz_ukb_connection.ps1`](create_mmz_ukb_connection.ps1) | Create the `UnifiedKBOAuthMMZ` connection (prints the redirect URI to register on the app). |
| [`create_mmz_agent.py`](create_mmz_agent.py) | Create the agent `Contoso-agent-kb3-mmz` in Project001. |
| [`test_mmz_ukb.py`](test_mmz_ukb.py) | Headless end-to-end validation of the `/ukb` path. |
| [`cursor_kb_bridge_mmz.py`](cursor_kb_bridge_mmz.py) | Local stdio MCP bridge exposing the KB to Cursor through the logged `/ukb` path. |
| [`set_persona.py`](set_persona.py) | Switch Snowflake / Databricks personas to demo per-user RLS. |

The APIM `/ukb` OBO broker itself is scripted in
[`../infra/create_ukb_apim_mmz.ps1`](../infra/create_ukb_apim_mmz.ps1) (also reproduced in the notebook).

## The core idea — one token → three audiences

An agent MCP tool carries **one** `Authorization` header = **one** audience, but a 3-source
per-user KB needs **three** different per-user audiences. APIM's `/ukb` policy performs three
**on-behalf-of (OBO)** token exchanges — one incoming user token becomes three downstream tokens
(Snowflake, Databricks, Search) — and injects each source's control headers. That OBO swap is
the whole unlock. Because the two data sources' `serverURL`s point back at APIM's `/snowflake`
and `/databricks` proxies, a single KB query logs three hops.

## Using it

**Foundry agent:** open `Contoso-agent-kb3-mmz` in the Project001 portal, **consent once** to
`UnifiedKBOAuthMMZ`, then ask e.g. *"revenue, headcount, and my recent Microsoft 365 docs by region."*

**Cursor:** `az login`, wire `cursor_kb_bridge_mmz.py` into the **global**
`%USERPROFILE%\.cursor\mcp.json` (Cursor reads the global file, not the workspace one), restart
Cursor. Smoke-test first:

```powershell
..\.venv-snow\Scripts\python.exe cursor_kb_bridge_mmz.py --selftest "revenue and headcount by region"
```
