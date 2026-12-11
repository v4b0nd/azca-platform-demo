// Frontend only (simplest app)
using '../../infra/main.bicep'

param appName = 'samplweb'
param environmentName = 'dev'
param frontendImage = readEnvironmentVariable('FRONTEND_IMAGE', '')
param frontendTargetPort = 80
