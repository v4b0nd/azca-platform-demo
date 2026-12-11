// Azure Database for PostgreSQL Flexible Server, Entra ID auth only (password auth disabled).
// The app's managed identity is set as the Entra admin so the app can connect with a token.
// For production, make an Entra group the admin and grant the app a narrower database role instead.
param location string
param tags object
param name string
param skuName string = 'Standard_B1ms'
@allowed(['Burstable', 'GeneralPurpose', 'MemoryOptimized'])
param skuTier string = 'Burstable'
param version string = '16'
param storageSizeGB int = 32
param databaseName string
param adminPrincipalId string
param adminPrincipalName string
param highAvailability bool = false

resource pg 'Microsoft.DBforPostgreSQL/flexibleServers@2025-08-01' = {
  name: name
  location: location
  tags: tags
  sku: { name: skuName, tier: skuTier }
  properties: {
    version: version
    storage: { storageSizeGB: storageSizeGB, autoGrow: 'Enabled' }
    authConfig: {
      activeDirectoryAuth: 'Enabled'
      passwordAuth: 'Disabled'
      tenantId: subscription().tenantId
    }
    highAvailability: { mode: highAvailability ? 'ZoneRedundant' : 'Disabled' }
    backup: { backupRetentionDays: 7, geoRedundantBackup: 'Disabled' }
    network: { publicNetworkAccess: 'Enabled' }
  }
}

// Public endpoint restricted to Azure-hosted callers (0.0.0.0 rule). Replace with VNet integration / private endpoint for production.
resource fwAzure 'Microsoft.DBforPostgreSQL/flexibleServers/firewallRules@2025-08-01' = {
  parent: pg
  name: 'AllowAllAzureServicesAndResourcesWithinAzureIps'
  properties: { startIpAddress: '0.0.0.0', endIpAddress: '0.0.0.0' }
}

resource admin 'Microsoft.DBforPostgreSQL/flexibleServers/administrators@2025-08-01' = {
  parent: pg
  name: adminPrincipalId
  properties: {
    principalType: 'ServicePrincipal'
    principalName: adminPrincipalName
    tenantId: subscription().tenantId
  }
  dependsOn: [fwAzure]
}

resource db 'Microsoft.DBforPostgreSQL/flexibleServers/databases@2025-08-01' = {
  parent: pg
  name: databaseName
  properties: { charset: 'UTF8', collation: 'en_US.utf8' }
  dependsOn: [admin]
}

output name string = pg.name
output host string = pg.properties.fullyQualifiedDomainName
output databaseName string = db.name
