// Storage Account v2. Shared-key access disabled: apps use Entra ID (managed identity) only.
param location string
param tags object
param name string
@allowed(['Standard_LRS', 'Standard_ZRS', 'Standard_GRS', 'Standard_RAGRS', 'Standard_GZRS'])
param sku string = 'Standard_LRS'
param blobContainers array = []
param dataPrincipalId string

var blobDataContributorRoleId = 'ba92f5b4-2d11-453d-a403-e96b0029c9fe'
var queueDataContributorRoleId = '974c5e8b-45b9-4653-ba55-5f855dd0fb88'

resource st 'Microsoft.Storage/storageAccounts@2025-06-01' = {
  name: name
  location: location
  tags: tags
  kind: 'StorageV2'
  sku: { name: sku }
  properties: {
    accessTier: 'Hot'
    minimumTlsVersion: 'TLS1_2'
    supportsHttpsTrafficOnly: true
    allowBlobPublicAccess: false
    allowSharedKeyAccess: false
    defaultToOAuthAuthentication: true
    publicNetworkAccess: 'Enabled'
  }
}

resource blobSvc 'Microsoft.Storage/storageAccounts/blobServices@2025-06-01' = {
  parent: st
  name: 'default'
}

resource containers 'Microsoft.Storage/storageAccounts/blobServices/containers@2025-06-01' = [for c in blobContainers: {
  parent: blobSvc
  name: c
  properties: { publicAccess: 'None' }
}]

resource roles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for r in [blobDataContributorRoleId, queueDataContributorRoleId]: {
  name: guid(st.id, dataPrincipalId, r)
  scope: st
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', r)
    principalId: dataPrincipalId
    principalType: 'ServicePrincipal'
  }
}]

output name string = st.name
output blobEndpoint string = st.properties.primaryEndpoints.blob
output queueEndpoint string = st.properties.primaryEndpoints.queue
