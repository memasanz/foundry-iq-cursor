// =============================================================================
// Foundry IQ + Agentic Retrieval — infrastructure
// -----------------------------------------------------------------------------
// Deploys an Azure AI Foundry account + project, chat + embedding model
// deployments, and an Azure AI Search service configured for agentic retrieval
// (semantic ranker enabled), plus the RBAC wiring between them.
//
// Foundry IQ "knowledge bases" and "knowledge sources" are Azure AI Search
// DATA-PLANE objects (created after deployment via the Search REST API), not ARM
// resources — so they are NOT in this template. This template stands up the
// infrastructure the knowledge bases run on, and grants the identities that let
// the Foundry project create/query them.
//
// Region note: as of 2026-07, Azure AI Search is documented as CAPACITY-
// CONSTRAINED in eastus / eastus2 / westus / westus2 / northeurope. This template
// deploys everything to `location` (default eastus) by request, but keeps
// `searchLocation` as a separate param so the Search service can be pivoted to a
// non-constrained region (e.g. southcentralus, westus3, swedencentral) if the
// eastus Search deployment fails with a capacity error.
// Docs: learn.microsoft.com/azure/search/search-region-support
// =============================================================================

targetScope = 'resourceGroup'

@description('Region for the AI Foundry account, project, and model deployments.')
param location string = 'eastus'

@description('Region for the Azure AI Search service. Defaults to the same region as everything else. If Search creation fails with a capacity error, set this to a non-constrained region (e.g. southcentralus).')
param searchLocation string = 'eastus'

@description('Base name used to derive resource names. 3-16 lowercase alphanumerics.')
@minLength(3)
@maxLength(16)
param baseName string = 'mckfoundryiq'

@description('Foundry project display name.')
param projectDisplayName string = 'Finance Foundry IQ'

@description('Azure AI Search SKU. Basic or higher is required for managed-identity (RBAC) agentic retrieval.')
@allowed([
  'basic'
  'standard'
  'standard2'
  'standard3'
])
param searchSku string = 'basic'

@description('Semantic ranker billing plan on the search service. Required for agentic retrieval. "free" = 1000 queries/mo; "standard" = pay-as-you-go.')
@allowed([
  'free'
  'standard'
])
param semanticSearch string = 'free'

// --- Chat / query-planning model (used by agentic retrieval at low/medium effort) ---
@description('Deployment name for the chat model used for query planning.')
param chatDeploymentName string = 'gpt-5.4-mini'
@description('Chat model name from the OpenAI catalog.')
param chatModelName string = 'gpt-5.4-mini'
@description('Chat model version.')
param chatModelVersion string = '2026-03-17'
@description('Chat model capacity (thousands of TPM).')
param chatCapacity int = 20

// --- Embedding model (vectorization) ---
@description('Deployment name for the embedding model.')
param embeddingDeploymentName string = 'text-embedding-3-large'
@description('Embedding model name from the OpenAI catalog.')
param embeddingModelName string = 'text-embedding-3-large'
@description('Embedding model version.')
param embeddingModelVersion string = '1'
@description('Embedding model capacity (thousands of TPM).')
param embeddingCapacity int = 50

@description('Model deployment SKU. GlobalStandard is recommended and broadly available.')
@allowed([
  'GlobalStandard'
  'Standard'
])
param deploymentSku string = 'GlobalStandard'

// -----------------------------------------------------------------------------
// APIM Snowflake MCP proxy
//   Injects a User-Agent header on the search -> Snowflake MCP hop (Snowflake
//   rejects header-less calls with 391903). Required so the `foundryConnection`
//   (per-user OAuth passthrough) knowledge source can reach Snowflake from a
//   Foundry agent. See infra/modules/apim-snowflake-proxy.bicep.
// -----------------------------------------------------------------------------
@description('Deploy the APIM Consumption proxy in front of the Snowflake MCP endpoint.')
param deployApimProxy bool = true

@description('Snowflake account host (scheme included). e.g. https://jsiwpbu-kk09146.snowflakecomputing.com')
param snowflakeHost string = 'https://jsiwpbu-kk09146.snowflakecomputing.com'

@description('Path of the Snowflake MCP server (starts with /).')
param snowflakeMcpPath string = '/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server'

@description('User-Agent value APIM injects so Snowflake accepts the request.')
param snowflakeUserAgent string = 'AzureAISearch-FoundryIQ/1.0'

@description('APIM publisher email (admin notifications only).')
param apimPublisherEmail string = 'admin@MngEnvMCAP272547.onmicrosoft.com'

@description('APIM publisher/org name.')
param apimPublisherName string = 'Contoso Brain Finance'

// -----------------------------------------------------------------------------
// Derived names
// -----------------------------------------------------------------------------
var suffix = uniqueString(resourceGroup().id, baseName)
var aiServicesName = toLower('${baseName}${substring(suffix, 0, 5)}')
var projectName = '${baseName}-proj'
var searchServiceName = toLower('${baseName}-search-${substring(suffix, 0, 5)}')
var apimName = toLower('${baseName}-apim-${substring(suffix, 0, 5)}')

// Built-in role definition GUIDs
var roleSearchIndexDataContributor = '8ebe5a00-799e-43f5-93ac-243d3dce84a7'
var roleSearchServiceContributor = '7ca78c08-252a-4471-8644-bb5ff32d4ba0'
var roleCognitiveServicesUser = 'a97b65f3-24c7-4388-baec-2e87135dc908'

// =============================================================================
// Azure AI Foundry account (kind = AIServices) + project
// =============================================================================
resource aiServices 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: aiServicesName
  location: location
  kind: 'AIServices'
  sku: {
    name: 'S0'
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    allowProjectManagement: true
    customSubDomainName: aiServicesName
    disableLocalAuth: false
    publicNetworkAccess: 'Enabled'
  }
}

resource aiProject 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  parent: aiServices
  name: projectName
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    displayName: projectDisplayName
    description: 'Foundry IQ project for agentic retrieval over finance knowledge.'
  }
}

// =============================================================================
// Model deployments (serialized to avoid catalog throttling)
// =============================================================================
resource chatDeployment 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = {
  parent: aiServices
  name: chatDeploymentName
  sku: {
    name: deploymentSku
    capacity: chatCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: chatModelName
      version: chatModelVersion
    }
    versionUpgradeOption: 'OnceNewDefaultVersionAvailable'
  }
}

resource embeddingDeployment 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = {
  parent: aiServices
  name: embeddingDeploymentName
  dependsOn: [
    chatDeployment
  ]
  sku: {
    name: deploymentSku
    capacity: embeddingCapacity
  }
  properties: {
    model: {
      format: 'OpenAI'
      name: embeddingModelName
      version: embeddingModelVersion
    }
    versionUpgradeOption: 'OnceNewDefaultVersionAvailable'
  }
}

// =============================================================================
// Azure AI Search (agentic retrieval + semantic ranker)
// =============================================================================
resource searchService 'Microsoft.Search/searchServices@2025-05-01' = {
  name: searchServiceName
  location: searchLocation
  sku: {
    name: searchSku
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    replicaCount: 1
    partitionCount: 1
    hostingMode: 'Default'
    publicNetworkAccess: 'Enabled'
    disableLocalAuth: false
    authOptions: {
      aadOrApiKey: {
        aadAuthFailureMode: 'http403'
      }
    }
    semanticSearch: semanticSearch
  }
}

// =============================================================================
// RBAC wiring
//   - Foundry project MI -> Search: create & query knowledge bases / indexes
//   - Search MI -> Foundry account: call the LLM for query planning
// =============================================================================
resource searchIndexDataContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: searchService
  name: guid(aiProject.id, roleSearchIndexDataContributor, searchService.id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSearchIndexDataContributor)
    principalId: aiProject.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource searchServiceContributor 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: searchService
  name: guid(aiProject.id, roleSearchServiceContributor, searchService.id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleSearchServiceContributor)
    principalId: aiProject.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource cognitiveServicesUser 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  scope: aiServices
  name: guid(searchService.id, roleCognitiveServicesUser, aiServices.id)
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleCognitiveServicesUser)
    principalId: searchService.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

// =============================================================================
// APIM Snowflake MCP proxy (optional)
// =============================================================================
module apimProxy 'modules/apim-snowflake-proxy.bicep' = if (deployApimProxy) {
  name: 'apim-snowflake-proxy'
  params: {
    apimName: apimName
    location: location
    publisherEmail: apimPublisherEmail
    publisherName: apimPublisherName
    snowflakeHost: snowflakeHost
    snowflakeMcpPath: snowflakeMcpPath
    userAgent: snowflakeUserAgent
  }
}

// =============================================================================
// Outputs
// =============================================================================
output aiServicesName string = aiServices.name
output aiServicesEndpoint string = aiServices.properties.endpoint
output aiFoundryOpenAIEndpoint string = 'https://${aiServices.name}.openai.azure.com/'
output projectName string = aiProject.name
output projectPrincipalId string = aiProject.identity.principalId
output searchServiceName string = searchService.name
output searchEndpoint string = 'https://${searchService.name}.search.windows.net'
output searchPrincipalId string = searchService.identity.principalId
output chatDeployment string = chatDeployment.name
output embeddingDeployment string = embeddingDeployment.name
output location string = location
output searchLocation string = searchLocation

output apimProxyDeployed bool = deployApimProxy
output apimName string = deployApimProxy ? apimProxy.outputs.apimName : ''
output snowflakeMcpProxyUrl string = deployApimProxy ? apimProxy.outputs.mcpProxyUrl : ''
