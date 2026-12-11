// Azure Container Registry. Admin user disabled; pulls use managed identity (AcrPull).
param location string
param tags object
param name string
@allowed(['Basic', 'Standard', 'Premium'])
param sku string = 'Basic'
param pullPrincipalIds array

var acrPullRoleId = '7f951dda-4ed3-4680-a7ca-43fe172d538d'

resource acr 'Microsoft.ContainerRegistry/registries@2025-11-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: sku }
  properties: {
    adminUserEnabled: false
    publicNetworkAccess: 'Enabled'
  }
}

resource pull 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for p in pullPrincipalIds: {
  name: guid(acr.id, p, acrPullRoleId)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPullRoleId)
    principalId: p
    principalType: 'ServicePrincipal'
  }
}]

output name string = acr.name
output loginServer string = acr.properties.loginServer
output id string = acr.id
