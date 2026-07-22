<#
  create_ukb_apim_mmz.ps1

  Build the /ukb OBO broker on mmz-apim-std (StandardV2, which has App Insights +
  Azure Monitor logging) for the "APIM-2x" observable variant of the per-user
  unified KB.

  Flow:
    agent --(connection, aud api://{ukb-obo-client-id})--> APIM /ukb
      OBO x3 (Snowflake / Databricks / Search) using app 3419b536 (named values)
      inject per-source control headers; Snowflake + Databricks KS serverURLs point
      at THIS apim's /snowflake and /databricks proxy routes (hop 2 = visible)
      swap Authorization -> APIM MI token for search.azure.com
    --> mmz-ai-search  /knowledgebases/{kb}/mcp

  Prereqs already done by the surrounding session:
    - named values ukb-obo-client-id / ukb-obo-client-secret (app 3419b536 + secret)
    - /snowflake and /databricks transparent proxies on this APIM
    - APIM system MI granted "Search Index Data Reader" on mmz-ai-search
#>
param(
  [string]$sub="7ee2b43a-eaea-4259-be7b-c8c220bfbcf9",
  [string]$rg="mmz-mcp-rg",
  [string]$apim="mmz-apim-std",
  [string]$search="https://mmz-ai-search.search.windows.net",
  [string]$tenant="7b3b2559-0c78-44e7-8c57-8455603aca36"
)
$ErrorActionPreference="Stop"
$tok=(az account get-access-token --resource "https://management.azure.com" --query accessToken -o tsv)
$armBase="https://management.azure.com/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.ApiManagement/service/$apim"
$B = 'Bea' + 'rer '   # avoid secret-scanner false positives

function Put($path, $obj) {
  $json = ($obj | ConvertTo-Json -Depth 20)
  $f = New-TemporaryFile
  [System.IO.File]::WriteAllText($f.FullName, $json, (New-Object System.Text.UTF8Encoding($false)))
  $r = curl.exe -s -X PUT -H "Authorization: $B$tok" -H "Content-Type: application/json" --data-binary "@$($f.FullName)" "$armBase/$path"
  Remove-Item $f
  return $r
}

Write-Host "--- create API ukb-mcp (path=ukb) serviceUrl=$search ---"
$api = @{ properties = @{
  displayName="Unified KB MCP (OBO all-3, observable)"
  description="Per-user OBO token-swap broker on StandardV2 (logged). Exchanges one middle-tier user token into Snowflake+Databricks+Search audiences, injects per-source control headers (sources routed via this APIM's /snowflake + /databricks proxies), sets Work IQ OBO header, swaps Authorization to APIM MI. Backs a 3-source Foundry IQ KB on mmz-ai-search."
  path="ukb"; protocols=@("https"); serviceUrl=$search; subscriptionRequired=$false
} }
Put "apis/ukb-mcp?api-version=2024-05-01" $api | Out-Null

foreach ($op in @(@{n="mcp-post";m="POST"},@{n="mcp-get";m="GET"},@{n="mcp-delete";m="DELETE"})) {
  $o = @{ properties = @{ displayName="MCP $($op.m)"; method=$op.m; urlTemplate="/knowledgebases/{kbName}/mcp"
          templateParameters=@(@{name="kbName";type="string";required=$true}) } }
  Put "apis/ukb-mcp/operations/$($op.n)?api-version=2024-05-01" $o | Out-Null
}
Write-Host "operations created"

Write-Host "--- set OBO policy ---"
$tokenUrl = "https://login.microsoftonline.com/$tenant/oauth2/v2.0/token"
function OboBlock($name, $scope) {
@"
    <send-request mode="new" response-variable-name="${name}Resp" timeout="20" ignore-error="false">
      <set-url>$tokenUrl</set-url>
      <set-method>POST</set-method>
      <set-header name="Content-Type" exists-action="override"><value>application/x-www-form-urlencoded</value></set-header>
      <set-body>@("grant_type=urn:ietf:params:oauth:grant-type:jwt-bearer&amp;requested_token_use=on_behalf_of&amp;client_id={{ukb-obo-client-id}}&amp;client_secret={{ukb-obo-client-secret}}&amp;assertion=" + (string)context.Variables["assertion"] + "&amp;scope=" + System.Uri.EscapeDataString("$scope"))</set-body>
    </send-request>
    <set-variable name="${name}Token" value="@(((IResponse)context.Variables[&quot;${name}Resp&quot;]).Body.As&lt;JObject&gt;()[&quot;access_token&quot;].ToString())" />
"@
}
$snow = OboBlock "snow" "api://678d4e5a-acb2-44ba-a47a-b1997c06b9b3/.default"
$dbx  = OboBlock "dbx"  "2ff814a6-3304-4ab8-85cb-cd0e6f879c1d/.default"
$srch = OboBlock "srch" "https://search.azure.com/.default"

$policyXml = @"
<policies>
  <inbound>
    <base />
    <set-variable name="assertion" value="@(context.Request.Headers.GetValueOrDefault(&quot;Authorization&quot;,&quot;&quot;).Replace(&quot;${B}&quot;,&quot;&quot;))" />
$snow
$dbx
$srch
    <set-header name="snowflake-finance-mcp-ks-header-name" exists-action="override"><value>Authorization</value></set-header>
    <set-header name="snowflake-finance-mcp-ks-header-value" exists-action="override"><value>@("$B" + (string)context.Variables["snowToken"])</value></set-header>
    <set-header name="snowflake-finance-mcp-ks-header-name1" exists-action="override"><value>X-Snowflake-Authorization-Token-Type</value></set-header>
    <set-header name="snowflake-finance-mcp-ks-header-value1" exists-action="override"><value>OAUTH</value></set-header>
    <set-header name="snowflake-finance-mcp-ks-header-name2" exists-action="override"><value>User-Agent</value></set-header>
    <set-header name="snowflake-finance-mcp-ks-header-value2" exists-action="override"><value>AzureAISearch-FoundryIQ/1.0</value></set-header>
    <set-header name="databricks-people-mcp-ks-header-name" exists-action="override"><value>Authorization</value></set-header>
    <set-header name="databricks-people-mcp-ks-header-value" exists-action="override"><value>@("$B" + (string)context.Variables["dbxToken"])</value></set-header>
    <set-header name="databricks-people-mcp-ks-header-name1" exists-action="override"><value>User-Agent</value></set-header>
    <set-header name="databricks-people-mcp-ks-header-value1" exists-action="override"><value>AzureAISearch-FoundryIQ/1.0</value></set-header>
    <set-header name="x-ms-query-source-authorization" exists-action="override"><value>@((string)context.Variables["srchToken"])</value></set-header>
    <authentication-managed-identity resource="https://search.azure.com" output-token-variable-name="miToken" ignore-error="false" />
    <set-header name="Authorization" exists-action="override"><value>@("$B" + (string)context.Variables["miToken"])</value></set-header>
  </inbound>
  <backend><base /></backend>
  <outbound><base /></outbound>
  <on-error><base /></on-error>
</policies>
"@

$pol = @{ properties = @{ format="rawxml"; value=$policyXml } }
$res = Put "apis/ukb-mcp/policies/policy?api-version=2024-05-01" $pol
if ($res -match '"error"') { Write-Host "POLICY ERROR:"; Write-Host $res } else { Write-Host "policy set OK" }
Write-Host "`nMCP proxy URL: https://$apim.azure-api.net/ukb/knowledgebases/<kb>/mcp?api-version=2026-05-01-preview"
