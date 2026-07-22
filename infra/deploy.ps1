<#
.SYNOPSIS
  Deploys the Foundry IQ + agentic-retrieval infrastructure (main.bicep) to a
  resource group.

.DESCRIPTION
  Creates the resource group if needed, then runs an ARM (Bicep) deployment using
  main.bicepparam. Everything targets eastus by default.

  Azure AI Search is documented as capacity-constrained in eastus. If the Search
  service fails to create with an error like "the region ... does not have
  sufficient capacity" / "choose a different region", edit main.bicepparam and
  set  param searchLocation = 'southcentralus'  (or westus3 / swedencentral),
  then re-run this script. The AI Foundry account + models can stay in eastus.

.EXAMPLE
  ./deploy.ps1 -ResourceGroup mck-foundryiq-rg
#>
[CmdletBinding()]
param(
  [string] $ResourceGroup = 'mck-foundryiq-rg',
  [string] $Location = 'eastus',
  [string] $SubscriptionId = '7ee2b43a-eaea-4259-be7b-c8c220bfbcf9', # ME-MngEnvMCAP272547-memasanz-1
  [string] $ParamFile = 'main.bicepparam',
  [switch] $WhatIf
)

$ErrorActionPreference = 'Stop'
Set-Location -Path $PSScriptRoot

Write-Host "==> Setting subscription $SubscriptionId" -ForegroundColor Cyan
az account set --subscription $SubscriptionId

Write-Host "==> Ensuring resource group '$ResourceGroup' in $Location" -ForegroundColor Cyan
az group create --name $ResourceGroup --location $Location --only-show-errors | Out-Null

$deploymentName = "foundryiq-$(Get-Date -Format 'yyyyMMdd-HHmmss')"

if ($WhatIf) {
  Write-Host "==> what-if for deployment '$deploymentName'" -ForegroundColor Yellow
  az deployment group what-if `
    --resource-group $ResourceGroup `
    --name $deploymentName `
    --parameters $ParamFile
  return
}

Write-Host "==> Deploying '$deploymentName' (this can take 5-10 min)" -ForegroundColor Cyan
az deployment group create `
  --resource-group $ResourceGroup `
  --name $deploymentName `
  --parameters $ParamFile `
  --query "properties.outputs" `
  -o jsonc

if ($LASTEXITCODE -ne 0) {
  Write-Error "Deployment failed. If the failure is the Search service capacity in eastus, set 'searchLocation' in main.bicepparam to southcentralus and re-run."
  exit $LASTEXITCODE
}

Write-Host "==> Done. Next: create the knowledge base / knowledge source via the Azure AI Search REST API (data plane). See README.md." -ForegroundColor Green
