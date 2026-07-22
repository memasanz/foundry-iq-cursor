from azure.identity import DefaultAzureCredential
from azure.ai.projects import AIProjectClient
from dotenv import load_dotenv
import os
REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))
load_dotenv(dotenv_path=os.path.join(REPO_ROOT, ".env"), override=True)
EP = os.environ["MCK_PROJECT_ENDPOINT"]
proj = AIProjectClient(endpoint=EP, credential=DefaultAzureCredential())
oai = proj.get_openai_client()
r = oai.responses.create(
    input="For each region give total revenue and active headcount in one table.",
    extra_body={"agent_reference": {"name": "Contoso-agent-unified-oauth", "type": "agent_reference"}, "tool_choice": "required"},
)
print(getattr(r, "output_text", None))
