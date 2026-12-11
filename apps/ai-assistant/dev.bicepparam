// Frontend + backend API + Cosmos DB + Foundry project (for models and hosted agents)
using '../../infra/main.bicep'

param appName = 'aiassist'
param environmentName = 'dev'
param frontendImage = readEnvironmentVariable('FRONTEND_IMAGE', '')
param backendImage = readEnvironmentVariable('BACKEND_IMAGE', '')
param backendTargetPort = 8000

param enableBackendApi = true

param enableCosmos = true
param cosmosContainers = [
  { name: 'conversations', partitionKey: '/userId' }
]

param enableFoundry = true
// Add model deployments once you've picked a model/version available in your region, e.g.
// param foundryModelDeployments = [
//   { name: 'chat', model: '<model-name>', version: '<model-version>', sku: 'GlobalStandard', capacity: 10 }
// ]
