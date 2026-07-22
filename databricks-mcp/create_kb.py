"""
Create a PAT-authenticated knowledge source + knowledge base for the Databricks
People MCP server, mirroring foundry-iq/finalize_pat_kb.py (the Snowflake PAT KB).

This is the portal-usable / shared-identity KB: it authenticates to Databricks with
the DATABRICKS_TOKEN PAT (storedHeaders), so it runs as that PAT's user (admin -> all
regions per the row_access_map). Per-user OAuth is handled by the direct agent tool
(Contoso-agent-databricks-oauth) and, next, the unified KB via OBO.

It will:
  1. Validate the PAT against the Databricks MCP server (tools/list).
  2. (Re)create the storedHeaders knowledge source `databricks-people-mcp-pat-ks`.
  3. Ensure the knowledge base `people-knowledge-base-pat` (copies model config from
     the existing finance KB).
  4. Run a portal-style retrieve (no per-request headers) -> expect HTTP 200.

Usage (from databricks-mcp/):  ..\.venv-snow\Scripts\python.exe create_kb.py
"""
import os, json, subprocess, requests
from dotenv import load_dotenv
from azure.identity import DefaultAzureCredential

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

SEARCH_SERVICE  = os.getenv("SEARCH_SERVICE", "mckfoundryiq-search-p5pv4")
SEARCH_ENDPOINT = f"https://{SEARCH_SERVICE}.search.windows.net"
API_VERSION     = "2026-05-01-preview"
DBX_HOST        = os.environ["DATABRICKS_HOST"].rstrip("/")
MCP_ENDPOINT    = f"{DBX_HOST}/api/2.0/mcp/functions/people_catalog/core"
PAT             = os.environ["DATABRICKS_TOKEN"]

KS_NAME  = "databricks-people-mcp-pat-ks"
KB_NAME  = "people-knowledge-base-pat"
KB_MODEL_SRC = "finance-knowledge-base"          # copy the model config from here
USER_AGENT = "AzureAISearch-FoundryIQ/1.0"

# The Databricks managed MCP exposes each UC function as catalog__schema__function.
TOOLS = [
    "people_catalog__core__people_metrics",
    "people_catalog__core__people_by_region",
    "people_catalog__core__people_by_role",
    "people_catalog__core__people_by_office",
    "people_catalog__core__people_by_employee_type",
]


def search_token():
    try:
        return DefaultAzureCredential(process_timeout=30).get_token("https://search.azure.com/.default").token
    except Exception:
        return subprocess.check_output(
            ["az", "account", "get-access-token", "--resource", "https://search.azure.com",
             "--query", "accessToken", "-o", "tsv"], shell=True, text=True).strip()


def step(msg): print("\n" + "=" * 78 + f"\n{msg}\n" + "=" * 78)


# ---------------------------------------------------------------------------
step("1. Validate the PAT directly against the Databricks MCP server")
r = requests.post(MCP_ENDPOINT,
                  headers={"Authorization": f"Bearer {PAT}",
                           "Content-Type": "application/json",
                           "Accept": "application/json, text/event-stream",
                           "User-Agent": USER_AGENT},
                  json={"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
print("tools/list ->", r.status_code)
if r.status_code != 200:
    print(r.text[:500]); raise SystemExit("PAT invalid / endpoint unreachable.")
# Response may be SSE; extract the JSON payload.
txt = r.text
if "data:" in txt:
    txt = "".join(l[5:].strip() for l in txt.splitlines() if l.startswith("data:"))
tools = [t["name"] for t in json.loads(txt).get("result", {}).get("tools", [])]
print("PAT valid. Tools:", tools)

# ---------------------------------------------------------------------------
step("2. (Re)create the storedHeaders knowledge source")
tok = search_token()
h = {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}

ks_body = {
    "name": KS_NAME,
    "kind": "mcpServer",
    "description": "Databricks People MCP (UC Functions over people_catalog.core) with static "
                   "PAT auth for portal/UI use. Runs as the PAT's user (admin -> all regions).",
    "mcpServerParameters": {
        "serverURL": MCP_ENDPOINT,
        "authentication": {
            "kind": "storedHeaders",
            "storedHeadersParameters": {
                "headers": {
                    "User-Agent": USER_AGENT,
                    "Authorization": f"Bearer {PAT}",
                }
            }
        },
        "tools": [{
            "name": t,
            "outputParsing": {"kind": "auto"},
            "inclusionMode": "reranked",
            "maxOutputTokens": 2000,
        } for t in TOOLS],
    },
}
r = requests.put(f"{SEARCH_ENDPOINT}/knowledgesources/{KS_NAME}?api-version={API_VERSION}",
                 headers=h, json=ks_body)
print("PUT knowledge source ->", r.status_code)
if r.status_code >= 300:
    print(r.text[:800]); raise SystemExit(1)

# ---------------------------------------------------------------------------
step("3. Ensure the knowledge base exists (copy model config from the finance KB)")
src = requests.get(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_MODEL_SRC}?api-version={API_VERSION}", headers=h)
src.raise_for_status()
src_body = src.json()
kb_body = {
    "name": KB_NAME,
    "description": "PAT-authenticated Databricks people KB for the Azure AI Search portal playground.",
    "knowledgeSources": [{"name": KS_NAME}],
    "models": src_body.get("models"),
}
r = requests.put(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_NAME}?api-version={API_VERSION}",
                 headers=h, json=kb_body)
print("PUT knowledge base ->", r.status_code)
if r.status_code >= 300:
    print(r.text[:800]); raise SystemExit(1)

# ---------------------------------------------------------------------------
step("4. PORTAL-STYLE retrieve (no control headers) -- this is what the UI does")
body = {
    "messages": [{"role": "user", "content": [{"type": "text", "text": "How many active people are there by region?"}]}],
    "knowledgeSourceParams": [{"knowledgeSourceName": KS_NAME, "kind": "mcpServer"}],
    "maxRuntimeInSeconds": 90,
}
r = requests.post(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_NAME}/retrieve?api-version={API_VERSION}",
                  headers={"Authorization": f"Bearer {tok}", "Content-Type": "application/json"},
                  json=body)
print("retrieve ->", r.status_code)
data = r.json()
if r.status_code != 200:
    print(json.dumps(data, indent=1)[:1000]); raise SystemExit(1)
for m in data.get("response", []):
    for c in m.get("content", []):
        if c.get("type") == "text":
            print("\nANSWER:\n", c["text"])
print(f"\nSUCCESS: {KB_NAME} works from the portal path (no control headers).")
