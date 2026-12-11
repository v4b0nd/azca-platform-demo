// Service Bus namespace with optional queues and topics. Local (SAS) auth disabled.
param location string
param tags object
param name string
@allowed(['Basic', 'Standard', 'Premium'])
param sku string = 'Standard'
param queues array = []
@description('Topics need Standard or Premium. [{ name: "orders", subscriptions: ["billing"] }]')
param topics array = []
param dataPrincipalId string

var senderRoleId = '69a216fc-b8fb-44d8-bc22-1f3c2cd27a39'
var receiverRoleId = '4f6d3b9b-027b-4f4c-9142-0e5a2a2247e0'

resource sb 'Microsoft.ServiceBus/namespaces@2026-01-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: sku, tier: sku }
  properties: {
    disableLocalAuth: true
    minimumTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
  }
}

resource q 'Microsoft.ServiceBus/namespaces/queues@2026-01-01' = [for name in queues: {
  parent: sb
  name: name
}]

resource t 'Microsoft.ServiceBus/namespaces/topics@2026-01-01' = [for topic in topics: {
  parent: sb
  name: topic.name
}]

module subs 'servicebus-subscriptions.bicep' = [for (topic, i) in topics: {
  name: 'sbsubs-${i}'
  params: {
    namespaceName: sb.name
    topicName: topic.name
    subscriptions: topic.?subscriptions ?? []
  }
  dependsOn: [t]
}]

resource roles 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for r in [senderRoleId, receiverRoleId]: {
  name: guid(sb.id, dataPrincipalId, r)
  scope: sb
  properties: {
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', r)
    principalId: dataPrincipalId
    principalType: 'ServicePrincipal'
  }
}]

output name string = sb.name
output fullyQualifiedNamespace string = '${sb.name}.servicebus.windows.net'
