param namespaceName string
param topicName string
param subscriptions array

resource sub 'Microsoft.ServiceBus/namespaces/topics/subscriptions@2026-01-01' = [for s in subscriptions: {
  name: '${namespaceName}/${topicName}/${s}'
}]
