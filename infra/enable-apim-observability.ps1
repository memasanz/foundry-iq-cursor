<#
  enable-apim-observability.ps1

  Phase 1 APIM observability (no KB changes). Wires the APIM instance that fronts
  the per-user MCP sources (/ukb OBO broker + /snowflake proxy) to Application
  Insights + Log Analytics so you can SEE every call the Foundry agent makes,
  per source, per user.

  What it creates (idempotent PUTs):
    1. Log Analytics workspace   mck-foundryiq-law
    2. Workspace-based App Insights  mck-foundryiq-appi
    3. APIM logger 'appinsights'  (applicationInsights, instrumentationKey)
    4. APIM service-level diagnostic 'applicationinsights'
         - 100% fixed sampling, verbosity=information, alwaysLog=allErrors
         - logs selected request headers (User-Agent, x-source, mcp-session-id)
         - does NOT log Authorization (per-user OBO bearer stays out of telemetry)
    5. Azure Monitor diagnostic setting  apim-to-law  (GatewayLogs -> LA workspace)

  Scope note: APIM only observes the FOUNDRY AGENT path. Cursor talks to Search
  directly (bypasses APIM) and Work IQ is Search->Graph internal (unproxyable).

  Run:  pwsh ./infra/enable-apim-observability.ps1
#>

$ErrorActionPreference = "Stop"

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

$Sub   = Req 'AZURE_SUBSCRIPTION_ID'
$RG    = Req 'MCK_RESOURCE_GROUP'
$Loc   = "eastus"
$APIM  = Req 'MCK_APIM_NAME'
$LAW   = Req 'MCK_LAW'
$APPI  = Req 'MCK_APPI'
$Api   = "2024-05-01"

az account set --subscription $Sub | Out-Null

$apimId = "/subscriptions/$Sub/resourceGroups/$RG/providers/Microsoft.ApiManagement/service/$APIM"
$base   = "https://management.azure.com$apimId"

function Put-Arm($uri, $obj) {
  $json = $obj | ConvertTo-Json -Depth 10
  $tmp  = [System.IO.Path]::GetTempFileName()
  [System.IO.File]::WriteAllText($tmp, $json, (New-Object System.Text.UTF8Encoding($false)))
  az rest --method PUT --uri $uri --headers "Content-Type=application/json" --body "@$tmp" -o none
  Remove-Item $tmp -Force
}

# 1. Log Analytics workspace ------------------------------------------------
Write-Host "[1/5] Log Analytics workspace $LAW"
$lawId = az monitor log-analytics workspace show -g $RG -n $LAW --query id -o tsv 2>$null
if (-not $lawId) {
  $lawId = az monitor log-analytics workspace create -g $RG -n $LAW -l $Loc --query id -o tsv
}

# 2. Workspace-based Application Insights -----------------------------------
Write-Host "[2/5] Application Insights $APPI"
$appi = az monitor app-insights component create --app $APPI -g $RG -l $Loc --workspace $lawId `
          --query "{id:id, key:instrumentationKey}" -o json | ConvertFrom-Json
$appiId = $appi.id
$key    = $appi.key

# 3. APIM logger ------------------------------------------------------------
Write-Host "[3/5] APIM logger 'appinsights'"
Put-Arm "$base/loggers/appinsights?api-version=$Api" @{
  properties = @{
    loggerType  = "applicationInsights"
    description = "App Insights logger (per-source observability)"
    resourceId  = $appiId
    credentials = @{ instrumentationKey = $key }
  }
}

# 4. APIM service-level diagnostic -----------------------------------------
Write-Host "[4/5] APIM diagnostic 'applicationinsights'"
Put-Arm "$base/diagnostics/applicationinsights?api-version=$Api" @{
  properties = @{
    loggerId              = "$apimId/loggers/appinsights"
    alwaysLog             = "allErrors"
    sampling              = @{ samplingType = "fixed"; percentage = 100 }
    verbosity             = "information"
    httpCorrelationProtocol = "W3C"
    # Log useful, non-secret headers only. Authorization is intentionally omitted.
    frontend = @{ request = @{ headers = @("User-Agent", "x-source", "mcp-session-id") } }
    backend  = @{ request = @{ headers = @("User-Agent") } }
  }
}

# 5. Gateway logs -> Log Analytics -----------------------------------------
Write-Host "[5/5] Diagnostic setting apim-to-law (GatewayLogs -> LA)"
az monitor diagnostic-settings create --name apim-to-law --resource $apimId --workspace $lawId `
  --logs    '[{\"category\":\"GatewayLogs\",\"enabled\":true}]' `
  --metrics '[{\"category\":\"AllMetrics\",\"enabled\":true}]' -o none

Write-Host ""
Write-Host "Done. Telemetry appears in ~1-3 min."
Write-Host "  App Insights : $APPI  (Transaction search / Application map)"
Write-Host "  Log Analytics: $LAW"
Write-Host ""
Write-Host "Sample KQL (App Insights - requests per source):"
Write-Host '  requests | where timestamp > ago(1h)'
Write-Host '  | extend src = tostring(customDimensions[''Request-x-source''])'
Write-Host '  | summarize count() by url, resultCode, src'
