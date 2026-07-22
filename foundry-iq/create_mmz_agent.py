"""Create Contoso-agent-kb3-mmz in Project001 (mmz-ai-foundry-eastus2): a Foundry
agent whose SINGLE tool is the observable 3-source KB `people-finance-work-kb-oauth`
on mmz-ai-search, served through mmz-apim-std /ukb (StandardV2 -> App Insights logged).

Per-user-on-all-3 path (fully logged in mmz-apim-std):
  agent --(UnifiedKBOAuthMMZ: custom-OAuth, aud api://3419b536)--> APIM /ukb
    OBO x3 (Snowflake + Databricks + Search) --> mmz-ai-search KB /mcp
    --> Snowflake (via /snowflake proxy) + Databricks (via /databricks proxy) + Work IQ.

One interactive consent to 'UnifiedKBOAuthMMZ' is required per user before first use.
"""
import os
from azure.identity import AzureCliCredential
from azure.ai.projects import AIProjectClient
from dotenv import load_dotenv

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)

EP = os.environ["FOUNDRY_PROJECT_ENDPOINT"]
AGENT_NAME = os.getenv("AGENT_NAME", "Contoso-agent-kb3-mmz")
APIM_BASE = os.environ["UKB_APIM_BASE"]
KB_NAME = os.getenv("KB_NAME", "people-finance-work-kb-oauth")
KB_API_VERSION = os.getenv("KB_API_VERSION", "2026-05-01-preview")
KB_MCP_URL = (f"{APIM_BASE}/ukb/knowledgebases/{KB_NAME}/mcp"
              f"?api-version={KB_API_VERSION}")
CONNECTION_ID = os.getenv("UKB_CONNECTION_ID", "UnifiedKBOAuthMMZ")

proj = AIProjectClient(endpoint=EP, credential=AzureCliCredential(process_timeout=60))

instructions = (
    "You have ONE tool, 'unified_kb' (knowledge_base_retrieve), a per-user knowledge base "
    "spanning three sources, each scoped to the signed-in user's permissions:\n"
    "  - Snowflake finance: revenue, bookings, margin, pipeline (per-user row-level security).\n"
    "  - Databricks people: headcount, FTE, allocation by region/role/office/employee-type.\n"
    "  - Microsoft 365 Work IQ: the user's own documents, emails, meetings, and activity.\n"
    "The knowledge base answers ONE topic per call, so when a question spans topics "
    "(e.g. 'revenue AND headcount AND my recent docs by region'), call the tool SEPARATELY "
    "for each sub-question (one for finance, one for people, one for Microsoft 365), then "
    "combine the results. Always cite the returned data; never invent figures."
)

definition = {
    "kind": "prompt",
    "model": "gpt-4.1",
    "instructions": instructions,
    "tools": [{
        "type": "mcp",
        "server_label": "unified_kb",
        "server_url": KB_MCP_URL,
        "require_approval": "never",
        "project_connection_id": CONNECTION_ID,
    }],
}

resp = proj.agents.create_version(
    AGENT_NAME,
    body={
        "definition": definition,
        "description": ("Observable per-user OAuth over ONE KB = Snowflake finance + "
                        "Databricks people + M365 Work IQ, via mmz-apim-std /ukb OBO (logged)."),
    },
)
d = resp.as_dict() if hasattr(resp, "as_dict") else dict(resp)
print("Agent version created:", d.get("name"), "v" + str(d.get("version")))
print("Tool ->", d["definition"]["tools"][0]["server_url"])
print("\nNEXT: open the agent in the Foundry portal (Project001), sign in / consent once to "
      "'UnifiedKBOAuthMMZ', then ask: 'revenue, headcount, and my recent Microsoft 365 docs by region'.")
