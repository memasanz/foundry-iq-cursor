# Test the Finance MCP Server endpoint with a tools/list call.
# Usage:
#   $env:SNOWFLAKE_PAT = "<your-PAT>"   # or it will be read from the User env var
#   .\test-endpoint.ps1

$pat = $env:SNOWFLAKE_PAT
if (-not $pat) { $pat = [Environment]::GetEnvironmentVariable("SNOWFLAKE_PAT", "User") }
if (-not $pat) { Write-Error "Set `$env:SNOWFLAKE_PAT to your Programmatic Access Token first."; exit 1 }

$uri = "https://rezvpii-ni47513.snowflakecomputing.com/api/v2/databases/finance_db/schemas/core/mcp-servers/finance_mcp_server"

$body = @{
    jsonrpc = "2.0"
    id      = 1
    method  = "tools/list"
    params  = @{}
} | ConvertTo-Json -Depth 5

$headers = @{
    "Content-Type"  = "application/json"
    "Accept"        = "application/json"
    "Authorization" = "Bearer $pat"
}

try {
    $resp = Invoke-RestMethod -Method Post -Uri $uri -Headers $headers -Body $body
    $resp | ConvertTo-Json -Depth 10
} catch {
    Write-Host "Request failed:" -ForegroundColor Red
    $_.Exception.Message
    if ($_.ErrorDetails.Message) { $_.ErrorDetails.Message }
}
