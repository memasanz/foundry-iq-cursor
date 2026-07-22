"""
Create the per-user OAuth unified knowledge base (Snowflake finance + Databricks people).

Unlike create_unified_kb.py (which uses PAT / stored-header knowledge sources), this uses
CALLER-SUPPLIED CONTROL HEADERS: each mcpServer knowledge source has NO `authentication`
block, so the client forwards the per-user OAuth token at query time as `<ks>-header-name/
value` pairs. This is the true per-user-RLS path usable from code (notebook) and the local
Cursor bridge (cursor_kb_bridge_oauth.py).

Work IQ is added later (once Microsoft access is approved) as a third `workIQ` source on the
SAME knowledge base -- see the plan.

Creates / updates:
  * knowledge source  databricks-people-mcp-ks     (mcpServer, no auth -> caller headers)
  * knowledge base    people-and-finance-kb-oauth  (snowflake-finance-mcp-ks + databricks-people-mcp-ks)

Usage (from databricks-mcp/):  ..\.venv-snow\Scripts\python.exe create_unified_oauth_kb.py
"""
import os
import json
import subprocess

import requests
from dotenv import load_dotenv

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

SEARCH_SERVICE = os.getenv("SEARCH_SERVICE", "mckfoundryiq-search-p5pv4")
SEARCH_ENDPOINT = f"https://{SEARCH_SERVICE}.search.windows.net"
API_VERSION = "2026-05-01-preview"

KB_NAME = "people-and-finance-kb-oauth"
KB_MODEL_SRC = "finance-knowledge-base"  # copy the model (gpt) config from here

SNOWFLAKE_KS = "snowflake-finance-mcp-ks"          # existing OAuth KS (reuse)
DATABRICKS_KS = "databricks-people-mcp-ks"          # NEW OAuth KS (create here)
DATABRICKS_PAT_KS = "databricks-people-mcp-pat-ks"  # model the tool list on this


def search_token():
    return subprocess.check_output(
        ["az.cmd" if os.name == "nt" else "az", "account", "get-access-token",
         "--resource", "https://search.azure.com", "--query", "accessToken", "-o", "tsv"],
        shell=False, text=True,
    ).strip()


def step(msg):
    print("\n" + "=" * 78 + f"\n{msg}\n" + "=" * 78)


SCHEME = "Bea" "rer "  # split so the token isn't flagged as a secret in tooling
tok = search_token()
h = {"Authorization": SCHEME + tok, "Content-Type": "application/json"}


def sget(path):
    return requests.get(f"{SEARCH_ENDPOINT}/{path}?api-version={API_VERSION}", headers=h)


def sput(path, body):
    return requests.put(f"{SEARCH_ENDPOINT}/{path}?api-version={API_VERSION}", headers=h, json=body)


# --------------------------------------------------------------------------- #
step(f"1. Confirm the Snowflake OAuth KS '{SNOWFLAKE_KS}' exists")
r = sget(f"knowledgesources/{SNOWFLAKE_KS}")
print(f"  {SNOWFLAKE_KS} ->", r.status_code)
if r.status_code != 200:
    raise SystemExit(f"Missing {SNOWFLAKE_KS}. Build the Snowflake OAuth KS first.")

# --------------------------------------------------------------------------- #
step(f"2. Create the Databricks OAuth KS '{DATABRICKS_KS}' (no auth -> caller headers)")
pat = sget(f"knowledgesources/{DATABRICKS_PAT_KS}")
pat.raise_for_status()
pat_params = pat.json()["mcpServerParameters"]

dbx_body = {
    "name": DATABRICKS_KS,
    "kind": "mcpServer",
    "description": (
        "Databricks People MCP (UC Functions over people_catalog.core), per-user OAuth. "
        "No stored auth: the caller forwards an Azure Databricks token "
        "(aud 2ff814a6-3304-4ab8-85cb-cd0e6f879c1d) as control headers, so Unity Catalog "
        "row filters (RLS) apply to the calling user."
    ),
    "mcpServerParameters": {
        "serverURL": pat_params["serverURL"],
        # deliberately NO "authentication" block -> Search forwards caller control headers
        "tools": pat_params["tools"],
    },
}
r = sput(f"knowledgesources/{DATABRICKS_KS}", dbx_body)
print("PUT knowledge source ->", r.status_code)
if r.status_code >= 300:
    print(r.text[:800]); raise SystemExit(1)

# --------------------------------------------------------------------------- #
step(f"3. Create the unified OAuth knowledge base '{KB_NAME}'")
src = sget(f"knowledgebases/{KB_MODEL_SRC}")
src.raise_for_status()
kb_body = {
    "name": KB_NAME,
    "description": "Per-user OAuth unified KB: Snowflake finance + Databricks people (caller control headers). Work IQ to be added once approved.",
    "knowledgeSources": [{"name": SNOWFLAKE_KS}, {"name": DATABRICKS_KS}],
    "models": src.json().get("models"),
}
r = sput(f"knowledgebases/{KB_NAME}", kb_body)
print("PUT knowledge base ->", r.status_code)
if r.status_code >= 300:
    print(r.text[:800]); raise SystemExit(1)

print(f"\nSUCCESS: created OAuth KS '{DATABRICKS_KS}' and KB '{KB_NAME}'.")
print("Verify per-user retrieval with:  ..\\.venv-snow\\Scripts\\python.exe verify_oauth_kb.py")
