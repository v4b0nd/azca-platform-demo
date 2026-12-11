// One user-assigned managed identity shared by the app's container apps.
// Every data-plane resource grants RBAC to this identity, so no connection strings or keys are needed.
param location string
param tags object
param name string

resource uami 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: name
  location: location
  tags: tags
}

output id string = uami.id
output name string = uami.name
output principalId string = uami.properties.principalId
output clientId string = uami.properties.clientId
