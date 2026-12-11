// Microsoft Foundry resource (AIServices account) + project, ready for Foundry Agent Service / hosted agents.
// The agents themselves are deployed with azd (`azd ai agent ...`) or the Foundry SDK, not with this template.
param location string
param tags object
param accountName string
param projectName string
@description('[{ name: "gpt-4o-mini", model: "gpt-4o-mini", version: "2024-07-18", sku: "GlobalStandard", capacity: 10 }]')
param modelDeployments array = []
param registryName string
@description('Principal (the app identity) that calls models / agents from the container apps')
param callerPrincipalId string

var foundryUserRoleId = '53ca6127-db72-4b80-b1b0-d745d6d5456d' // "Foundry User" (formerly Azure AI User)
var acrPullRoleId = '7f951dda-4ed3-4680-a7ca-43fe172d538d'

resource account 'Microsoft.CognitiveServices/accounts@2025-06-01' = {
  name: accountName
  location: location
  tags: tags
  kind: 'AIServices'
  sku: { name: 'S0' }
  identity: { type: 'SystemAssigned' }
  properties: {
    customSubDomainName: accountName
    allowProjectManagement: true
    disableLocalAuth: true
    publicNetworkAccess: 'Enabled'
  }
}

resource project 'Microsoft.CognitiveServices/accounts/projects@2025-06-01' = {
  parent: account
  name: projectName
  location: location
  identity: { type: 'SystemAssigned' }
  properties: {
    displayName: projectName
  }
}

@batchSize(1)
resource deployments 'Microsoft.CognitiveServices/accounts/deployments@2025-06-01' = [for d in modelDeployments: {
  parent: account
  name: d.name
  sku: { name: d.?sku ?? 'GlobalStandard', capacity: d.?capacity ?? 10 }
  properties: {
    model: { format: d.?format ?? 'OpenAI', name: d.model, version: d.version }
  }
  dependsOn: [project]
}]

resource acr 'Microsoft.ContainerRegistry/registries@2025-11-01' existing = {
  name: registryName
}

// Hosted agents: Agent Service pulls the agent image from ACR using the project's managed identity.
resource projectAcrPull 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(acr.id, project.id, acrPullRoleId)
  scope: acr
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', acrPullRoleId)
    principalId: project.identity.principalId
    principalType: 'ServicePrincipal'
  }
}

resource callerRole 'Microsoft.Authorization/roleAssignments@2022-04-01' = {
  name: guid(account.id, callerPrincipalId, foundryUserRoleId)
  scope: account
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', foundryUserRoleId)
    principalId: callerPrincipalId
    principalType: 'ServicePrincipal'
  }
}

output accountName string = account.name
output projectName string = project.name
output projectEndpoint string = 'https://${accountName}.services.ai.azure.com/api/projects/${projectName}'
output openAiEndpoint string = 'https://${accountName}.openai.azure.com/'
