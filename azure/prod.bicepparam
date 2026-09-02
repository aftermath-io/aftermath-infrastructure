using './main.bicep'

param location = 'westeurope'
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
