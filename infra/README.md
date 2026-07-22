# Foundry IQ + Agentic Retrieval — infrastructure

Bicep to stand up an **Azure AI Foundry IQ** environment with **agentic retrieval**, so you can attach knowledge (including the existing Snowflake Finance MCP server) and let Foundry plan + run multi-step retrieval.

## What gets deployed

| Resource | Type / API | Notes |
|---|---|---|
| AI Foundry account | `Microsoft.CognitiveServices/accounts@2025-06-01` (`kind=AIServices`, `allowProjectManagement:true`) | System-assigned identity, custom subdomain |
| Foundry project | `Microsoft.CognitiveServices/accounts/projects@2025-06-01` | System-assigned identity |
| Chat deployment | `…/deployments@2025-06-01` | `gpt-5.4-mini` 2026-03-17, GlobalStandard — used for query planning |
| Embedding deployment | `…/deployments@2025-06-01` | `text-embedding-3-large` v1 (3072-dim), GlobalStandard |
| AI Search | `Microsoft.Search/searchServices@2025-05-01` | `basic` SKU, **semantic ranker enabled** (required for agentic retrieval), managed identity, AAD-or-key auth |
| 3 role assignments | `…/roleAssignments@2022-04-01` | See RBAC below |

### RBAC wiring
- **Foundry project MI → Search service**: `Search Index Data Contributor` + `Search Service Contributor` — lets the project create/query knowledge bases & indexes.
- **Search service MI → Foundry account**: `Cognitive Services User` — lets Search call the chat model for query planning.

> Knowledge bases and knowledge sources are **Azure AI Search data-plane objects** (Search REST API `2026-05-01-preview` / `2026-04-01` GA), **not** ARM resources. This template only builds the infra + RBAC they run on. Create them after deployment (see below).

## Region note (important)

Everything defaults to **eastus** by request. However, **Azure AI Search is documented as capacity-constrained in eastus** (also eastus2/westus/westus2/northeurope). If the Search service fails with a capacity error:

1. Edit `main.bicepparam` → set `param searchLocation = 'southcentralus'` (or `westus3` / `swedencentral`).
2. Re-run `deploy.ps1`.

The Foundry account + models can stay in eastus; only Search needs to move. `searchLocation` is a separate param exactly for this.

## Deploy

```powershell
cd infra
# preview
./deploy.ps1 -ResourceGroup <your-rg> -WhatIf
# deploy
./deploy.ps1 -ResourceGroup <your-rg>
```

Defaults come from repo-root `.env` (`DEPLOY_RESOURCE_GROUP`, `AZURE_SUBSCRIPTION_ID`) and region `eastus`. Override with `-ResourceGroup` / `-SubscriptionId` / `-Location`.

Validate locally without deploying:

```powershell
az bicep build --file main.bicep
```

## After deployment — connect knowledge + the Snowflake MCP server

1. **Knowledge source / knowledge base** — call the Azure AI Search data-plane REST API against the `searchEndpoint` output using AAD auth (`DefaultAzureCredential`), api-version `2026-05-01-preview`. Point the vectorizer at the `text-embedding-3-large` deployment and the query-planning model at the `gpt-5.4-mini` deployment (both on the Foundry account).
2. **Snowflake MCP as a tool** — the MCP-over-OAuth tool is configured on the Foundry **agent** (OAuth Identity Passthrough), not in this infra. See `../snowflake-mcp/entra-foundry-setup.md` for the connection config (endpoint, client IDs, scopes) and the verified end-to-end setup.

## Outputs

`aiServicesName`, `aiServicesEndpoint`, `aiFoundryOpenAIEndpoint`, `projectName`, `projectPrincipalId`, `searchServiceName`, `searchEndpoint`, `searchPrincipalId`, `chatDeployment`, `embeddingDeployment`, `location`, `searchLocation`.
