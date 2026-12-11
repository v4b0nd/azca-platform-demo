// Log Analytics workspace + workspace-based Application Insights (always deployed)
param location string
param tags object
param logAnalyticsName string
param appInsightsName string
param retentionInDays int = 30

resource law 'Microsoft.OperationalInsights/workspaces@2025-07-01' = {
  name: logAnalyticsName
  location: location
  tags: tags
  properties: {
    sku: { name: 'PerGB2018' }
    retentionInDays: retentionInDays
  }
}

resource appi 'Microsoft.Insights/components@2020-02-02' = {
  name: appInsightsName
  location: location
  tags: tags
  kind: 'web'
  properties: {
    Application_Type: 'web'
    WorkspaceResourceId: law.id
  }
}

output logAnalyticsName string = law.name
output logAnalyticsId string = law.id
output appInsightsConnectionString string = appi.properties.ConnectionString
