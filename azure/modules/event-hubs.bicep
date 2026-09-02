param location string
param namespaceName string

resource namespace 'Microsoft.EventHub/namespaces@2024-01-01' = {
  name: namespaceName
  location: location
  sku: {
    name: 'Standard'
    tier: 'Standard'
    capacity: 1
  }
  properties: {
    kafkaEnabled: true
    minimumTlsVersion: '1.2'
    publicNetworkAccess: 'Enabled'
    isAutoInflateEnabled: true
    maximumThroughputUnits: 4
  }
}

resource events 'Microsoft.EventHub/namespaces/eventhubs@2024-01-01' = {
  parent: namespace
  name: 'aftermath-events'
  properties: {
    partitionCount: 3
    messageRetentionInDays: 1
  }
}

resource traces 'Microsoft.EventHub/namespaces/eventhubs@2024-01-01' = {
  parent: namespace
  name: 'aftermath-traces'
  properties: {
    partitionCount: 3
    messageRetentionInDays: 1
  }
}

resource authRule 'Microsoft.EventHub/namespaces/authorizationRules@2024-01-01' = {
  parent: namespace
  name: 'AftermathApp'
  properties: {
    rights: [
      'Listen'
      'Send'
    ]
  }
}

output namespaceName string = namespace.name
@secure()
output connectionString string = authRule.listKeys().primaryConnectionString
