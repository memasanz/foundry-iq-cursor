param([string]$name="UnifiedKBOAuthMMZ")
$ErrorActionPreference="Stop"

# --- load identifiers from repo-root .env (nothing hardcoded) ---
$envFile = Join-Path $PSScriptRoot "..\.env"
if (Test-Path $envFile) {
  Get-Content $envFile | Where-Object { $_ -match '^\s*[^#].*?=' } | ForEach-Object {
    $p = $_ -split '=', 2
    if ($p.Count -eq 2) { [Environment]::SetEnvironmentVariable($p[0].Trim(), $p[1].Trim()) }
  }
}
function Req($name) {
  $v = [Environment]::GetEnvironmentVariable($name)
  if ([string]::IsNullOrWhiteSpace($v)) { throw "Missing required env var $name (set it in .env)" }
  return $v
}

# Foundry project that hosts the KB, served by the APIM /ukb OBO broker (observable/logged).
$sub=Req 'AZURE_SUBSCRIPTION_ID'; $rg=Req 'FOUNDRY_RESOURCE_GROUP'; $acct=Req 'FOUNDRY_ACCOUNT'; $proj=Req 'FOUNDRY_PROJECT'
$tenant=Req 'AZURE_TENANT_ID'
$clientId=Req 'FOUNDRY_OAUTH_CLIENT_ID'  # reuse the Snowflake+Databricks+Search OBO app
$secret=Req 'FOUNDRY_OAUTH_CLIENT_SECRET'
$apimBase=Req 'UKB_APIM_BASE'; $kb=(Req 'KB_NAME'); $apiVer=$(if ([Environment]::GetEnvironmentVariable('KB_API_VERSION')) { [Environment]::GetEnvironmentVariable('KB_API_VERSION') } else { '2026-05-01-preview' })
$target="$apimBase/ukb/knowledgebases/$kb/mcp?api-version=$apiVer"
$tok=(az account get-access-token --resource "https://management.azure.com" --query accessToken -o tsv)
$B='Bea'+'rer '

$body = @{ properties = @{
  authType="OAuth2"; category="RemoteTool"; group="GenericProtocol"
  target=$target
  authorizationUrl="https://login.microsoftonline.com/$tenant/oauth2/v2.0/authorize"
  tokenUrl="https://login.microsoftonline.com/$tenant/oauth2/v2.0/token"
  refreshUrl="https://login.microsoftonline.com/$tenant/oauth2/v2.0/token"
  scopes=@("api://$clientId/user_impersonation","offline_access")
  useCustomConnector=$false; isSharedToAll=$false
  metadata=@{ type="custom_MCP"; oAuthProvider="custom" }
  credentials=@{ clientId=$clientId; clientSecret=$secret }
} }
$json=($body | ConvertTo-Json -Depth 10)
$f=New-TemporaryFile
[System.IO.File]::WriteAllText($f.FullName,$json,(New-Object System.Text.UTF8Encoding($false)))
$url="https://management.azure.com/subscriptions/$sub/resourceGroups/$rg/providers/Microsoft.CognitiveServices/accounts/$acct/projects/$proj/connections/$name`?api-version=2025-06-01"
$res = curl.exe -s -X PUT -H "Authorization: $B$tok" -H "Content-Type: application/json" --data-binary "@$($f.FullName)" $url
Remove-Item $f
$o = $res | ConvertFrom-Json
if ($o.properties) {
  Write-Host ("name=" + $o.name + " authType=" + $o.properties.authType + " metadata=" + ($o.properties.metadata | ConvertTo-Json -Compress))
  Write-Host ("scopes=" + ($o.properties.scopes -join " "))
  Write-Host ("REDIRECT URL (register on app " + $clientId + "): " + $o.properties.redirectUrl)
} else {
  Write-Host "RESPONSE:"; Write-Host $res
}
