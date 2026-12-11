// Generic container app, used for both the frontend and the backend API.
param location string
param tags object
param name string
param environmentId string
param identityId string
param identityClientId string
param registryServer string
param image string
param targetPort int
@description('true = reachable from the internet; false = only reachable inside the Container Apps environment')
param externalIngress bool
@description('Extra environment variables: [{ name: "X", value: "y" }]')
param env array = []
param minReplicas int = 0
param maxReplicas int = 3
param cpu string = '0.5'
param memory string = '1Gi'

resource app 'Microsoft.App/containerApps@2025-07-01' = {
  name: name
  location: location
  tags: tags
  identity: {
    type: 'UserAssigned'
    userAssignedIdentities: { '${identityId}': {} }
  }
  properties: {
    managedEnvironmentId: environmentId
    workloadProfileName: 'Consumption'
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: externalIngress
        targetPort: targetPort
        transport: 'auto'
        allowInsecure: false
      }
      registries: [
        { server: registryServer, identity: identityId }
      ]
    }
    template: {
      containers: [
        {
          name: 'main'
          image: image
          resources: { cpu: json(cpu), memory: memory }
          env: concat([{ name: 'AZURE_CLIENT_ID', value: identityClientId }], env)
        }
      ]
      scale: {
        minReplicas: minReplicas
        maxReplicas: maxReplicas
      }
    }
  }
}

output name string = app.name
output fqdn string = app.properties.configuration.ingress.fqdn
