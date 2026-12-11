// Frontend + internal backend API + PostgreSQL + Storage + Service Bus, API published through APIM
using '../../infra/main.bicep'

param appName = 'shopapi'
param environmentName = 'dev'
param frontendImage = readEnvironmentVariable('FRONTEND_IMAGE', '')
param backendImage = readEnvironmentVariable('BACKEND_IMAGE', '')
param frontendTargetPort = 3000
param backendTargetPort = 8080

param enableBackendApi = true

param enablePostgres = true
param postgresDatabaseName = 'shop'

param enableStorage = true
param storageContainers = ['uploads', 'invoices']

param enableServiceBus = true
param serviceBusQueues = ['order-created']
param serviceBusTopics = [
  { name: 'order-events', subscriptions: ['billing', 'shipping'] }
]

param enableApim = true
param apimSku = 'Consumption'
param apimPublisherEmail = 'platform-team@example.com' // change me
param apimPublisherName = 'Shop Platform'
