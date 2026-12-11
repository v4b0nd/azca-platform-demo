// API Management in front of the backend API container app.
// Imports a pass-through API ("/api/*" -> backend) that you can replace with an OpenAPI import later.
param location string
param tags object
param name string
@allowed(['Consumption', 'Developer', 'BasicV2', 'StandardV2', 'Basic', 'Standard', 'Premium'])
param sku string = 'Consumption'
param publisherEmail string
param publisherName string
param backendUrl string
param apiPath string = 'api'
param appInsightsConnectionString string = ''

resource apim 'Microsoft.ApiManagement/service@2024-05-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: sku, capacity: sku == 'Consumption' ? 0 : 1 }
  identity: { type: 'SystemAssigned' }
  properties: {
    publisherEmail: publisherEmail
    publisherName: publisherName
  }
}

resource api 'Microsoft.ApiManagement/service/apis@2024-05-01' = {
  parent: apim
  name: 'backend-api'
  properties: {
    displayName: 'Backend API'
    path: apiPath
    protocols: ['https']
    serviceUrl: backendUrl
    subscriptionRequired: true
  }
}

resource ops 'Microsoft.ApiManagement/service/apis/operations@2024-05-01' = [for m in ['GET', 'POST', 'PUT', 'PATCH', 'DELETE']: {
  parent: api
  name: 'all-${toLower(m)}'
  properties: {
    displayName: '${m} /*'
    method: m
    urlTemplate: '/*'
  }
}]

resource logger 'Microsoft.ApiManagement/service/loggers@2024-05-01' = if (!empty(appInsightsConnectionString)) {
  parent: apim
  name: 'appinsights'
  properties: {
    loggerType: 'applicationInsights'
    credentials: { connectionString: appInsightsConnectionString }
  }
}

output name string = apim.name
output gatewayUrl string = apim.properties.gatewayUrl
output apiUrl string = '${apim.properties.gatewayUrl}/${apiPath}'
