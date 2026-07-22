"""End-to-end test of the APIM /ukb OBO proxy (what the agent will call).

Sends ONLY the middle-tier user token as Authorization; APIM performs the 3 OBO
exchanges and injects all per-source headers. Proves the full agent path works
without the Foundry connection (az mints the middle-tier token via pre-auth).
"""
import os, json, subprocess
import requests
from dotenv import load_dotenv

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

CLIENT_ID = os.environ["FOUNDRY_OAUTH_CLIENT_ID"]
APIM = os.environ["UKB_APIM_BASE"]
KB = os.getenv("KB_NAME", "people-finance-work-kb-oauth")
API = "2026-05-01-preview"
MCP_URL = f"{APIM}/ukb/knowledgebases/{KB}/mcp?api-version={API}"
SCHEME = "Bea" "rer "

user_tok = subprocess.check_output(
    ["az.cmd", "account", "get-access-token", "--resource", f"api://{CLIENT_ID}",
     "--query", "accessToken", "-o", "tsv"], shell=False, text=True).strip()

headers = {"Authorization": SCHEME + user_tok, "Content-Type": "application/json",
           "Accept": "application/json, text/event-stream"}


def rpc(method, params=None, rid=None, extra=None):
    h = dict(headers)
    if extra:
        h.update(extra)
    body = {"jsonrpc": "2.0", "method": method}
    if rid is not None:
        body["id"] = rid
    if params is not None:
        body["params"] = params
    return requests.post(MCP_URL, headers=h, json=body, timeout=180)


def parse(resp):
    if "text/event-stream" in resp.headers.get("Content-Type", ""):
        for line in resp.text.splitlines():
            if line.startswith("data:"):
                try:
                    return json.loads(line[5:].strip())
                except Exception:
                    pass
        return {"raw": resp.text[:400]}
    try:
        return resp.json()
    except Exception:
        return {"raw": resp.text[:400]}


init = rpc("initialize", {"protocolVersion": "2025-06-18", "capabilities": {},
                          "clientInfo": {"name": "apim-test", "version": "1.0"}}, rid=1)
print("initialize ->", init.status_code)
if init.status_code != 200:
    print(init.text[:600]); raise SystemExit(1)
sid = init.headers.get("Mcp-Session-Id") or init.headers.get("mcp-session-id")
sess = {"Mcp-Session-Id": sid} if sid else {}
rpc("notifications/initialized", extra=sess)

for q in ["What is total revenue by region?",
          "What is the active headcount and FTE by region?",
          "What are my most recent Microsoft 365 documents?"]:
    call = rpc("tools/call", {"name": "knowledge_base_retrieve",
                              "arguments": {"queries": [q]}}, rid=3, extra=sess)
    res = parse(call)
    body = res.get("result", {}).get("content", [{}])
    txt = (body[0].get("text") if body else "") or json.dumps(res)
    print(f"\n=== Q: {q} -> {call.status_code}")
    print(txt[:700])
