using './main.bicep'

// Everything in eastus by request. If the Search service fails to create with a
// capacity error (eastus Search is documented as capacity-constrained), change
// searchLocation to a non-constrained region such as 'southcentralus',
// 'westus3', or 'swedencentral' and redeploy — the rest can stay in eastus.
param location = 'eastus'
param searchLocation = 'eastus'

param baseName = 'mckfoundryiq'
param projectDisplayName = 'Finance Foundry IQ'

param searchSku = 'basic'
param semanticSearch = 'free'

param chatDeploymentName = 'gpt-5.4-mini'
param chatModelName = 'gpt-5.4-mini'
param chatModelVersion = '2026-03-17'
param chatCapacity = 20

param embeddingDeploymentName = 'text-embedding-3-large'
param embeddingModelName = 'text-embedding-3-large'
param embeddingModelVersion = '1'
param embeddingCapacity = 50

param deploymentSku = 'GlobalStandard'
