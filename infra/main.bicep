// =====================================================================================
// Modular Azure Container Apps platform
// Always deployed : monitoring, managed identity, ACR, Key Vault, Container Apps env, frontend app
// Pick and choose : backend API, Storage v2, PostgreSQL, Cosmos DB, Service Bus, APIM, Foundry
// One .bicepparam file per app per environment turns components on and off.
// =====================================================================================
targetScope = 'resourceGroup'

@description('Short app name: 2-10 lowercase letters/numbers. Used in every resource name.')
@minLength(2)
@maxLength(10)
param appName string

@allowed(['dev', 'test', 'prod'])
param environmentName string = 'dev'

param location string = resourceGroup().location
param tags object = {}

// ---------- feature flags ----------
param enableBackendApi bool = false
param enableStorage bool = false
param enablePostgres bool = false
param enableCosmos bool = false
param enableServiceBus bool = false
@description('Needs enableBackendApi = true. APIM fronts the backend API.')
param enableApim bool = false
param enableFoundry bool = false

// ---------- container apps ----------
@description('Leave empty on first deploy: a public placeholder image is used until the pipeline pushes yours.')
param frontendImage string = ''
param backendImage string = ''
param frontendTargetPort int = 80
param backendTargetPort int = 80
param frontendMinReplicas int = 0
param backendMinReplicas int = 0
param maxReplicas int = 3
param acrSku string = 'Basic'

// ---------- component options ----------
param storageSku string = 'Standard_LRS'
param storageContainers array = []

param postgresSkuName string = 'Standard_B1ms'
param postgresSkuTier string = 'Burstable'
param postgresVersion string = '16'
param postgresDatabaseName string = 'appdb'

param cosmosServerless bool = true
param cosmosDatabaseName string = 'appdb'
param cosmosContainers array = [
  { name: 'items', partitionKey: '/id' }
]

param serviceBusSku string = 'Standard'
param serviceBusQueues array = []
param serviceBusTopics array = []

param apimSku string = 'Consumption'
param apimPublisherEmail string = ''
param apimPublisherName string = ''

param foundryModelDeployments array = []

// ---------- naming ----------
var base = '${appName}-${environmentName}'
var suffix = take(uniqueString(subscription().id, resourceGroup().id, appName, environmentName), 6)
var allTags = union(tags, { app: appName, environment: environmentName, managedBy: 'bicep' })
var placeholderImage = 'mcr.microsoft.com/k8se/quickstart:latest' // listens on port 80
var deployApim = enableApim && enableBackendApi
var isProd = environmentName == 'prod'

// ---------- core (always) ----------
module monitoring 'modules/monitoring.bicep' = {
  name: 'monitoring'
  params: {
    location: location
    tags: allTags
    logAnalyticsName: 'log-${base}'
    appInsightsName: 'appi-${base}'
    retentionInDays: isProd ? 90 : 30
  }
}

module identity 'modules/identity.bicep' = {
  name: 'identity'
  params: { location: location, tags: allTags, name: 'id-${base}' }
}

module registry 'modules/registry.bicep' = {
  name: 'registry'
  params: {
    location: location
    tags: allTags
    name: 'cr${appName}${environmentName}${suffix}'
    sku: acrSku
    pullPrincipalIds: [identity.outputs.principalId]
  }
}

module keyVault 'modules/keyvault.bicep' = {
  name: 'keyvault'
  params: {
    location: location
    tags: allTags
    name: take('kv-${appName}-${environmentName}-${suffix}', 24)
    appPrincipalId: identity.outputs.principalId
    enablePurgeProtection: isProd
  }
}

module cae 'modules/containerAppsEnv.bicep' = {
  name: 'containerAppsEnv'
  params: {
    location: location
    tags: allTags
    name: 'cae-${base}'
    logAnalyticsName: monitoring.outputs.logAnalyticsName
  }
}

// ---------- optional data / messaging / AI ----------
module storage 'modules/storage.bicep' = if (enableStorage) {
  name: 'storage'
  params: {
    location: location
    tags: allTags
    name: 'st${appName}${environmentName}${suffix}'
    sku: storageSku
    blobContainers: storageContainers
    dataPrincipalId: identity.outputs.principalId
  }
}

module postgres 'modules/postgres.bicep' = if (enablePostgres) {
  name: 'postgres'
  params: {
    location: location
    tags: allTags
    name: 'psql-${base}-${suffix}'
    skuName: postgresSkuName
    skuTier: postgresSkuTier
    version: postgresVersion
    databaseName: postgresDatabaseName
    adminPrincipalId: identity.outputs.principalId
    adminPrincipalName: identity.outputs.name
    highAvailability: false
  }
}

module cosmos 'modules/cosmos.bicep' = if (enableCosmos) {
  name: 'cosmos'
  params: {
    location: location
    tags: allTags
    name: 'cosmos-${base}-${suffix}'
    serverless: cosmosServerless
    databaseName: cosmosDatabaseName
    containers: cosmosContainers
    dataPrincipalId: identity.outputs.principalId
  }
}

module serviceBus 'modules/servicebus.bicep' = if (enableServiceBus) {
  name: 'servicebus'
  params: {
    location: location
    tags: allTags
    name: 'sb-${base}-${suffix}'
    sku: serviceBusSku
    queues: serviceBusQueues
    topics: serviceBusTopics
    dataPrincipalId: identity.outputs.principalId
  }
}

module foundry 'modules/foundry.bicep' = if (enableFoundry) {
  name: 'foundry'
  params: {
    location: location
    tags: allTags
    accountName: 'aif-${base}-${suffix}'
    projectName: '${appName}-${environmentName}'
    modelDeployments: foundryModelDeployments
    registryName: registry.outputs.name
    callerPrincipalId: identity.outputs.principalId
  }
}

// ---------- settings handed to the apps as environment variables ----------
var commonEnv = [
  { name: 'APPLICATIONINSIGHTS_CONNECTION_STRING', value: monitoring.outputs.appInsightsConnectionString }
  { name: 'AZURE_KEY_VAULT_URI', value: keyVault.outputs.uri }
]
var storageEnv = enableStorage ? [
  { name: 'AZURE_STORAGE_BLOB_ENDPOINT', value: storage!.outputs.blobEndpoint }
  { name: 'AZURE_STORAGE_QUEUE_ENDPOINT', value: storage!.outputs.queueEndpoint }
] : []
var postgresEnv = enablePostgres ? [
  { name: 'PGHOST', value: postgres!.outputs.host }
  { name: 'PGDATABASE', value: postgres!.outputs.databaseName }
  { name: 'PGUSER', value: identity.outputs.name }
  { name: 'PGSSLMODE', value: 'require' }
] : []
var cosmosEnv = enableCosmos ? [
  { name: 'AZURE_COSMOS_ENDPOINT', value: cosmos!.outputs.endpoint }
  { name: 'AZURE_COSMOS_DATABASE', value: cosmos!.outputs.databaseName }
] : []
var serviceBusEnv = enableServiceBus ? [
  { name: 'AZURE_SERVICEBUS_FULLY_QUALIFIED_NAMESPACE', value: serviceBus!.outputs.fullyQualifiedNamespace }
] : []
var foundryEnv = enableFoundry ? [
  { name: 'AZURE_AI_PROJECT_ENDPOINT', value: foundry!.outputs.projectEndpoint }
  { name: 'AZURE_OPENAI_ENDPOINT', value: foundry!.outputs.openAiEndpoint }
] : []
var dataEnv = concat(storageEnv, postgresEnv, cosmosEnv, serviceBusEnv, foundryEnv)

// ---------- container apps ----------
// Backend: internal-only unless APIM is on (APIM outside a VNet needs a public backend URL).
module backend 'modules/containerApp.bicep' = if (enableBackendApi) {
  name: 'backend'
  params: {
    location: location
    tags: allTags
    name: 'ca-${appName}-api-${environmentName}'
    environmentId: cae.outputs.id
    identityId: identity.outputs.id
    identityClientId: identity.outputs.clientId
    registryServer: registry.outputs.loginServer
    image: empty(backendImage) ? placeholderImage : backendImage
    targetPort: empty(backendImage) ? 80 : backendTargetPort
    externalIngress: deployApim
    minReplicas: backendMinReplicas
    maxReplicas: maxReplicas
    env: concat(commonEnv, dataEnv)
  }
}

// Frontend: always public. Gets the data settings directly only when there is no separate backend.
module frontend 'modules/containerApp.bicep' = {
  name: 'frontend'
  params: {
    location: location
    tags: allTags
    name: 'ca-${appName}-web-${environmentName}'
    environmentId: cae.outputs.id
    identityId: identity.outputs.id
    identityClientId: identity.outputs.clientId
    registryServer: registry.outputs.loginServer
    image: empty(frontendImage) ? placeholderImage : frontendImage
    targetPort: empty(frontendImage) ? 80 : frontendTargetPort
    externalIngress: true
    minReplicas: frontendMinReplicas
    maxReplicas: maxReplicas
    env: concat(
      commonEnv,
      enableBackendApi ? [{ name: 'BACKEND_API_URL', value: 'https://${backend!.outputs.fqdn}' }] : dataEnv
    )
  }
}

module apim 'modules/apim.bicep' = if (deployApim) {
  name: 'apim'
  params: {
    location: location
    tags: allTags
    name: 'apim-${base}-${suffix}'
    sku: apimSku
    publisherEmail: apimPublisherEmail
    publisherName: apimPublisherName
    backendUrl: 'https://${backend!.outputs.fqdn}'
    appInsightsConnectionString: monitoring.outputs.appInsightsConnectionString
  }
}

// ---------- outputs (read by scripts/deploy.sh) ----------
output acrName string = registry.outputs.name
output acrLoginServer string = registry.outputs.loginServer
output frontendAppName string = frontend.outputs.name
output frontendUrl string = 'https://${frontend.outputs.fqdn}'
output backendAppName string = enableBackendApi ? backend!.outputs.name : ''
output backendFqdn string = enableBackendApi ? backend!.outputs.fqdn : ''
output apimApiUrl string = deployApim ? apim!.outputs.apiUrl : ''
output keyVaultName string = keyVault.outputs.name
output foundryProjectEndpoint string = enableFoundry ? foundry!.outputs.projectEndpoint : ''
output identityClientId string = identity.outputs.clientId
output frontendTargetPort int = frontendTargetPort
output backendTargetPort int = backendTargetPort
