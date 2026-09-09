targetScope = 'resourceGroup'

param location string = resourceGroup().location
@description('Region for Azure Database for MySQL. Defaults to the primary deployment region.')
param mysqlLocation string = location
@description('Region for Azure Managed Redis. Defaults to the primary deployment region.')
param redisLocation string = location
param environment string = 'prod'
param prefix string = 'aftermath'

@secure()
param appKey string

@secure()
param mysqlAdminPassword string

param mysqlAdminUser string = 'aftermathadmin'
param mysqlDatabase string = 'aftermath'
param portalImageTag string = 'bootstrap'
param ingestionImageTag string = 'bootstrap'
param deployApps bool = false
param portalCentralDomain string = ''
param ingestionDomain string = ''
param portalEnvironment object = {}
@secure()
param portalSecrets object = {}
param ingestionEnvironment object = {}
@secure()
param ingestionSecrets object = {}

var suffix = uniqueString(subscription().subscriptionId, resourceGroup().id)
var acrName = '${prefix}${environment}${take(suffix, 6)}'
var mysqlName = '${prefix}-${environment}-${take(suffix, 8)}'
var eventHubNamespaceName = '${prefix}-${environment}-${take(suffix, 8)}'
var redisName = '${prefix}-${environment}-${take(suffix, 8)}'
var resolvedPortalCentralDomain = empty(portalCentralDomain)
  ? '${prefix}-${environment}-portal.${containerEnvironment.outputs.defaultDomain}'
  : portalCentralDomain
var resolvedIngestionDomain = empty(ingestionDomain)
  ? '${prefix}-${environment}-ingestion.${containerEnvironment.outputs.defaultDomain}'
  : ingestionDomain

module observability './modules/observability.bicep' = {
  name: 'observability'
  params: {
    location: location
    prefix: prefix
    environment: environment
  }
}

module registry './modules/registry.bicep' = {
  name: 'registry'
  params: {
    location: location
    registryName: acrName
  }
}

module containerEnvironment './modules/container-environment.bicep' = {
  name: 'container-environment'
  params: {
    location: location
    prefix: prefix
    environment: environment
    logAnalyticsCustomerId: observability.outputs.customerId
    logAnalyticsSharedKey: observability.outputs.sharedKey
  }
}

module mysql './modules/mysql.bicep' = {
  name: 'mysql'
  params: {
    location: mysqlLocation
    serverName: mysqlName
    administratorLogin: mysqlAdminUser
    administratorPassword: mysqlAdminPassword
    databaseName: mysqlDatabase
  }
}

module eventHubs './modules/event-hubs.bicep' = {
  name: 'event-hubs'
  params: {
    location: location
    namespaceName: eventHubNamespaceName
  }
}

module redis './modules/redis.bicep' = {
  name: 'redis'
  params: {
    location: redisLocation
    redisName: redisName
  }
}

module apps './modules/apps.bicep' = if (deployApps) {
  name: 'apps'
  params: {
    location: location
    prefix: prefix
    environment: environment
    containerEnvironmentId: containerEnvironment.outputs.id

    registryServer: registry.outputs.loginServer
    registryUsername: registry.outputs.username
    registryPassword: registry.outputs.password

    portalImage: '${registry.outputs.loginServer}/portal:${portalImageTag}'
    ingestionImage: '${registry.outputs.loginServer}/ingestion:${ingestionImageTag}'
    portalCentralDomain: resolvedPortalCentralDomain
    ingestionDomain: resolvedIngestionDomain
    portalEnvironment: portalEnvironment
    portalSecrets: portalSecrets
    ingestionEnvironment: ingestionEnvironment
    ingestionSecrets: ingestionSecrets

    appKey: appKey

    dbHost: mysql.outputs.fqdn
    dbDatabase: mysqlDatabase
    dbUsername: mysqlAdminUser
    dbPassword: mysqlAdminPassword

    redisHost: redis.outputs.host
    redisPort: redis.outputs.port
    redisPassword: redis.outputs.primaryKey

    kafkaBrokers: '${eventHubNamespaceName}.servicebus.windows.net:9093'
    kafkaConnectionString: eventHubs.outputs.connectionString
  }
}

output portalFqdn string = deployApps ? apps!.outputs.portalFqdn : ''
output ingestionFqdn string = deployApps ? apps!.outputs.ingestionFqdn : ''
output registryServer string = registry.outputs.loginServer
output mysqlHost string = mysql.outputs.fqdn
output redisHost string = redis.outputs.host
output eventHubNamespace string = eventHubNamespaceName
