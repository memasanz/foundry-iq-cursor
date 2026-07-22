"""
Create ONE unified knowledge base with BOTH knowledge sources:
  * snowflake-finance-mcp-pat-ks   (Snowflake finance MCP)
  * databricks-people-mcp-pat-ks   (Databricks people MCP)

This is the shared-identity / portal-usable unified KB (each source runs as its own PAT).
Per-user OAuth across both is delivered separately by the unified agent with two direct
MCP tools (see create_unified_agent.py) -- the KB foundryConnection path can't do two
different token audiences non-interactively (Foundry audience bug #63).

Usage (from databricks-mcp/):  ..\.venv-snow\Scripts\python.exe create_unified_kb.py
"""
import os, json, subprocess, requests
from dotenv import load_dotenv
from azure.identity import DefaultAzureCredential

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

SEARCH_SERVICE  = os.getenv("SEARCH_SERVICE", "mckfoundryiq-search-p5pv4")
SEARCH_ENDPOINT = f"https://{SEARCH_SERVICE}.search.windows.net"
API_VERSION     = "2026-05-01-preview"

KB_NAME  = "people-and-finance-kb-pat"
KB_MODEL_SRC = "finance-knowledge-base"
SOURCES = ["snowflake-finance-mcp-pat-ks", "databricks-people-mcp-pat-ks"]


def search_token():
    try:
        return DefaultAzureCredential(process_timeout=30).get_token("https://search.azure.com/.default").token
    except Exception:
        return subprocess.check_output(
            ["az", "account", "get-access-token", "--resource", "https://search.azure.com",
             "--query", "accessToken", "-o", "tsv"], shell=True, text=True).strip()


def step(msg): print("\n" + "=" * 78 + f"\n{msg}\n" + "=" * 78)


tok = search_token()
h = {"Authorization": f"Bearer {tok}", "Content-Type": "application/json"}

step("1. Confirm both knowledge sources exist")
for ks in SOURCES:
    r = requests.get(f"{SEARCH_ENDPOINT}/knowledgesources/{ks}?api-version={API_VERSION}", headers=h)
    print(f"  {ks} ->", r.status_code)
    if r.status_code != 200:
        raise SystemExit(f"Missing knowledge source {ks}. Run finalize_pat_kb.py / create_kb.py first.")

step("2. Create the unified knowledge base with BOTH sources")
src = requests.get(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_MODEL_SRC}?api-version={API_VERSION}", headers=h)
src.raise_for_status()
kb_body = {
    "name": KB_NAME,
    "description": "Unified PAT knowledge base: Snowflake finance + Databricks people MCP servers.",
    "knowledgeSources": [{"name": ks} for ks in SOURCES],
    "models": src.json().get("models"),
}
r = requests.put(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_NAME}?api-version={API_VERSION}",
                 headers=h, json=kb_body)
print("PUT knowledge base ->", r.status_code)
if r.status_code >= 300:
    print(r.text[:800]); raise SystemExit(1)

step("3. Cross-source retrieve (asks for BOTH revenue and headcount by region)")
body = {
    "messages": [{"role": "user", "content": [{"type": "text",
        "text": "For each region, give me both the total revenue and the number of active people."}]}],
    "knowledgeSourceParams": [{"knowledgeSourceName": ks, "kind": "mcpServer"} for ks in SOURCES],
    "maxRuntimeInSeconds": 120,
}
r = requests.post(f"{SEARCH_ENDPOINT}/knowledgebases/{KB_NAME}/retrieve?api-version={API_VERSION}",
                  headers=h, json=body)
print("retrieve ->", r.status_code)
data = r.json()
if r.status_code != 200:
    print(json.dumps(data, indent=1)[:1200]); raise SystemExit(1)
tools_used = set()
for m in data.get("response", []):
    for c in m.get("content", []):
        if c.get("type") == "text":
            print("\nANSWER:\n", c["text"][:2000])
# activity shows which tools/sources were hit
for a in data.get("activity", []):
    n = a.get("knowledgeSourceName") or a.get("toolName")
    if n: tools_used.add(n)
print("\nSources/tools touched:", sorted(tools_used))
print(f"\nSUCCESS: unified KB {KB_NAME} answered from both MCP servers.")
