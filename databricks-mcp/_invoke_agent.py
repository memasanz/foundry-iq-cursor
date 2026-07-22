from azure.identity import DefaultAzureCredential
from azure.ai.projects import AIProjectClient
EP = "https://mckfoundryiqp5pv4.services.ai.azure.com/api/projects/mckfoundryiq-proj"
proj = AIProjectClient(endpoint=EP, credential=DefaultAzureCredential())
oai = proj.get_openai_client()
r = oai.responses.create(
    input="For each region give total revenue and active headcount in one table.",
    extra_body={"agent_reference": {"name": "Contoso-agent-unified-oauth", "type": "agent_reference"}, "tool_choice": "required"},
)
print(getattr(r, "output_text", None))
