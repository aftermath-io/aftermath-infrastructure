using './main.bicep'

param location = 'germanywestcentral'
// Stateful services use Sweden Central because this subscription cannot
// provision MySQL or Managed Redis capacity in Germany West Central.
param mysqlLocation = 'swedencentral'
param redisLocation = 'swedencentral'
param environment = 'prod'
param prefix = 'aftermath'

// Do not commit real secrets. Supply these from CI/CD with --parameters.
param appKey = '<replace-in-pipeline>'
param mysqlAdminPassword = '<replace-in-pipeline>'

param mysqlAdminUser = 'aftermathadmin'
param mysqlDatabase = 'aftermath'

// Initial tags only. Your application pipelines replace these later.
param portalImageTag = 'bootstrap'
param ingestionImageTag = 'bootstrap'
param deployApps = false
// Public custom domains configured in the production Container Apps environment.
param portalCentralDomain = 'app.getaftermath.dev'
param ingestionDomain = 'ingest.getaftermath.dev'
// Add non-secret application variables to the matching tracked JSON map.
param portalEnvironment = loadJsonContent('./config/prod/portal.environment.json')
param ingestionEnvironment = loadJsonContent('./config/prod/ingestion.environment.json')
