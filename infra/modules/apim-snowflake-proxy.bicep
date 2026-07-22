// =============================================================================
// APIM (Consumption) — Snowflake MCP proxy
// -----------------------------------------------------------------------------
// A thin, transparent reverse proxy in front of the Snowflake MCP endpoint.
//
// WHY THIS EXISTS:
//   Azure AI Search's knowledge-source MCP client does NOT send a User-Agent
//   header. Snowflake's MCP/REST API rejects such calls with
//     391903 "Invalid or empty User-Agent header set: null".
//   In the PAT / query-time-control-header paths we inject User-Agent ourselves.
//   But the `foundryConnection` auth mode (per-user OAuth identity passthrough,
//   the only mode usable from a Foundry Agent) has NO slot for a static header,
//   so the search -> Snowflake hop always fails.
//
//   This APIM API injects `User-Agent` on the inbound side and forwards the
//   request (including the OAuth `Authorization: Bearer` header) unchanged to
//   Snowflake. The Foundry knowledge source then points at this proxy instead of
//   directly at Snowflake, unblocking end-to-end per-user OAuth passthrough.
//
// Consumption tier = serverless, provisions in ~5 min, pay-per-call. No
// subscription key is required (subscriptionRequired = false) so the only auth
// that flows is the caller's OAuth bearer, which we pass straight through.
// =============================================================================

@description('Globally-unique APIM service name.')
param apimName string

@description('Region for the APIM service.')
param location string

@description('APIM publisher email (admin notifications only).')
param publisherEmail string

@description('APIM publisher/org name.')
param publisherName string

@description('Snowflake account host, scheme included. e.g. https://jsiwpbu-kk09146.snowflakecomputing.com')
param snowflakeHost string

@description('Path of the Snowflake MCP server, starting with /. e.g. /api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server')
param snowflakeMcpPath string

@description('User-Agent value to inject so Snowflake accepts the request (fixes error 391903).')
param userAgent string = 'AzureAISearch-FoundryIQ/1.0'

@description('API URL suffix (path segment) under the APIM gateway.')
param apiPath string = 'snowflake'

resource apim 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: apimName
  location: location
  sku: {
    name: 'Consumption'
    capacity: 0
  }
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    publisherEmail: publisherEmail
    publisherName: publisherName
  }
}

resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: apim
  name: 'snowflake-mcp'
  properties: {
    displayName: 'Snowflake Finance MCP proxy'
    description: 'Transparent proxy to the Snowflake MCP endpoint that injects a User-Agent header (fixes Snowflake 391903) and forwards the OAuth bearer unchanged.'
    path: apiPath
    protocols: [
      'https'
    ]
    serviceUrl: snowflakeHost
    subscriptionRequired: false
  }
}

// Inject User-Agent on the way in. Everything else (Authorization: Bearer, body,
// query) is forwarded verbatim by the <base/> policies.
resource apiPolicy 'Microsoft.ApiManagement/service/apis/policies@2024-05-01' = {
  parent: api
  name: 'policy'
  properties: {
    format: 'rawxml'
    value: '<policies><inbound><base /><set-header name="User-Agent" exists-action="override"><value>${userAgent}</value></set-header></inbound><backend><base /></backend><outbound><base /></outbound><on-error><base /></on-error></policies>'
  }
}

// The MCP endpoint is a single fixed URL that is called with POST (streamable
// HTTP / JSON-RPC), GET (SSE fallback) and DELETE (session close).
resource opPost 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'mcp-post'
  properties: {
    displayName: 'MCP (POST)'
    method: 'POST'
    urlTemplate: snowflakeMcpPath
  }
}

resource opGet 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'mcp-get'
  properties: {
    displayName: 'MCP (GET/SSE)'
    method: 'GET'
    urlTemplate: snowflakeMcpPath
  }
}

resource opDelete 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = {
  parent: api
  name: 'mcp-delete'
  properties: {
    displayName: 'MCP (DELETE/session close)'
    method: 'DELETE'
    urlTemplate: snowflakeMcpPath
  }
}

@description('APIM gateway base URL.')
output gatewayUrl string = apim.properties.gatewayUrl

@description('Full MCP proxy URL to use as the knowledge-source serverURL.')
output mcpProxyUrl string = '${apim.properties.gatewayUrl}/${apiPath}${snowflakeMcpPath}'

output apimName string = apim.name
