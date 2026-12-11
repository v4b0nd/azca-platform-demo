// Frontend only, prod sizing
using '../../infra/main.bicep'

param appName = 'samplweb'
param environmentName = 'prod'
param frontendImage = readEnvironmentVariable('FRONTEND_IMAGE', '')
param frontendTargetPort = 80
param frontendMinReplicas = 1
