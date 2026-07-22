"""
Create the observable "APIM-2x" per-user unified KB on mmz-ai-search.

Knowledge sources (all per-user, control-header auth injected by the /ukb OBO broker):
  * snowflake-finance-mcp-ks  -> serverURL = mmz-apim-std /snowflake  proxy   (hop 2)
  * databricks-people-mcp-ks  -> serverURL = mmz-apim-std /databricks proxy   (hop 2)
  * workiq-m365-ks            -> workIQ (per-user OBO at query time via search token)
KB: people-finance-work-kb-oauth

Tool lists are copied from the working mck sources; KB model config is copied from an
existing mmz-ai-search KB so the deployment exists on the mmz Foundry account.

Usage (from foundry-iq/):  ..\.venv-snow\Scripts\python.exe create_mmz_ukb.py
"""
import os
import subprocess
import requests
from dotenv import load_dotenv

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

SRC_SEARCH = os.getenv("SEARCH_SERVICE", "mckfoundryiq-search-p5pv4")  # copy KS tool lists from here
DST_SEARCH = os.environ["DST_SEARCH_SERVICE"]                          # build here
API = os.getenv("KB_API_VERSION", "2026-05-01-preview")
KB_NAME = os.getenv("KB_NAME", "people-finance-work-kb-oauth")
KB_MODEL_SRC = os.getenv("KB_MODEL_SRC", "knowledgebase349")          # existing mmz KB to copy model config from

APIM = os.environ["UKB_APIM_BASE"]
SNOW_URL = f"{APIM}/snowflake/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server"
DBX_URL = f"{APIM}/databricks/api/2.0/mcp/functions/people_catalog/core"

SCHEME = "Bea" "rer "


def token():
    return subprocess.check_output(
        ["az.cmd" if os.name == "nt" else "az", "account", "get-access-token",
         "--resource", "https://search.azure.com", "--query", "accessToken", "-o", "tsv"],
        shell=False, text=True).strip()


H = {"Authorization": SCHEME + token(), "Content-Type": "application/json"}


def url(service, path):
    return f"https://{service}.search.windows.net/{path}?api-version={API}"


def get(service, path):
    return requests.get(url(service, path), headers=H)


def put(service, path, body):
    return requests.put(url(service, path), headers=H, json=body)


def step(m):
    print("\n" + "=" * 78 + f"\n{m}\n" + "=" * 78)


# 1. copy tool lists from working mck sources -------------------------------
step("1. Copy MCP tool lists from mck sources")
snow_src = get(SRC_SEARCH, "knowledgesources/snowflake-finance-mcp-ks"); snow_src.raise_for_status()
dbx_src = get(SRC_SEARCH, "knowledgesources/databricks-people-mcp-ks"); dbx_src.raise_for_status()
snow_tools = snow_src.json()["mcpServerParameters"].get("tools")
dbx_tools = dbx_src.json()["mcpServerParameters"].get("tools")
print(f"  snowflake tools: {len(snow_tools or [])}   databricks tools: {len(dbx_tools or [])}")

# 2. create the two mcpServer KS on mmz (serverURL -> APIM proxies) ----------
step("2. Create mcpServer knowledge sources on mmz-ai-search (via APIM proxies)")
snow_ks = {
    "name": "snowflake-finance-mcp-ks",
    "kind": "mcpServer",
    "description": "Snowflake Finance MCP (per-user OAuth). serverURL routes through mmz-apim-std /snowflake proxy (hop 2, logged). No stored auth: caller control headers carry the per-user Snowflake OAuth token.",
    "mcpServerParameters": {"serverURL": SNOW_URL, "tools": snow_tools},
}
dbx_ks = {
    "name": "databricks-people-mcp-ks",
    "kind": "mcpServer",
    "description": "Databricks People MCP (per-user OAuth). serverURL routes through mmz-apim-std /databricks proxy (hop 2, logged). No stored auth: caller control headers carry the per-user Databricks token.",
    "mcpServerParameters": {"serverURL": DBX_URL, "tools": dbx_tools},
}
for ks in (snow_ks, dbx_ks):
    r = put(DST_SEARCH, f"knowledgesources/{ks['name']}", ks)
    print(f"  PUT {ks['name']} -> {r.status_code}")
    if r.status_code >= 300:
        print(r.text[:900]); raise SystemExit(1)

# 3. work IQ KS -------------------------------------------------------------
step("3. Create Work IQ knowledge source on mmz-ai-search")
wiq = {"name": "workiq-m365-ks", "kind": "workIQ",
       "description": "Work IQ (Microsoft 365), per-user OBO at query time via x-ms-query-source-authorization."}
r = put(DST_SEARCH, "knowledgesources/workiq-m365-ks", wiq)
print(f"  PUT workiq-m365-ks -> {r.status_code}")
if r.status_code >= 300:
    print(r.text[:900]); raise SystemExit(1)

# 4. unified KB -------------------------------------------------------------
step(f"4. Create unified KB '{KB_NAME}'")
# Clean MI-based model config (search service MI has Cognitive Services OpenAI User
# on the Foundry account, so no apiKey is needed).
models = {
    "kind": "azureOpenAI",
    "azureOpenAIParameters": {
        "resourceUri": os.environ["FOUNDRY_OPENAI_ENDPOINT"],
        "deploymentId": "gpt-4.1",
        "apiKey": None,
        "modelName": "gpt-4.1",
        "authIdentity": None,
    },
}
kb = {
    "name": KB_NAME,
    "description": "Observable per-user OAuth unified KB: Snowflake finance + Databricks people + M365 Work IQ. Sources routed through mmz-apim-std proxies (APIM-2x logging).",
    "knowledgeSources": [{"name": "snowflake-finance-mcp-ks"},
                         {"name": "databricks-people-mcp-ks"},
                         {"name": "workiq-m365-ks"}],
    "models": [models],
}
r = put(DST_SEARCH, f"knowledgebases/{KB_NAME}", kb)
print(f"  PUT knowledgebases/{KB_NAME} -> {r.status_code}")
if r.status_code >= 300:
    print(r.text[:900]); raise SystemExit(1)
print(f"\nSUCCESS: created 3-source observable KB '{KB_NAME}' on {DST_SEARCH}.")
