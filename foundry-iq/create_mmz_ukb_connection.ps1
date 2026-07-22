param([string]$name="UnifiedKBOAuthMMZ")
$ErrorActionPreference="Stop"
# Project001 on mmz-ai-foundry-eastus2, KB served by mmz-apim-std /ukb (observable/logged).
$sub="7ee2b43a-eaea-4259-be7b-c8c220bfbcf9"; $rg="mmz-ai-foundry-eastus2-rg"; $acct="mmz-ai-foundry-eastus2"; $proj="Project001"
$tenant="7b3b2559-0c78-44e7-8c57-8455603aca36"
$clientId="3419b536-35cd-4e1d-801b-07eb9a6fe5e2"  # reuse the Snowflake+Databricks+Search OBO app
$secret=(Select-String -Path "C:\Users\memasanz\repos\mckinseybrain\.env" -Pattern '^FOUNDRY_OAUTH_CLIENT_SECRET=(.+)$').Matches[0].Groups[1].Value
$target="https://mmz-apim-std.azure-api.net/ukb/knowledgebases/people-finance-work-kb-oauth/mcp?api-version=2026-05-01-preview"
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
