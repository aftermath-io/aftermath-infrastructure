param location string
param prefix string
param environment string
param containerEnvironmentId string

param registryServer string
param registryUsername string
@secure()
param registryPassword string

param portalImage string
param ingestionImage string
param portalCentralDomain string
param ingestionDomain string
param portalEnvironment object
@secure()
param portalSecrets object
param ingestionEnvironment object
@secure()
param ingestionSecrets object

@secure()
param appKey string

param dbHost string
param dbDatabase string
param dbUsername string
@secure()
param dbPassword string

param redisHost string
param redisPort int
@secure()
param redisPassword string

param kafkaBrokers string
@secure()
param kafkaConnectionString string

var portalApplicationSecrets = [
  for secret in items(portalSecrets): {
    name: 'portal-${replace(toLower(secret.key), '_', '-')}'
    value: string(secret.value)
  }
]

var ingestionApplicationSecrets = [
  for secret in items(ingestionSecrets): {
    name: 'ingestion-${replace(toLower(secret.key), '_', '-')}'
    value: string(secret.value)
  }
]

var infrastructureSecrets = [
  {
    name: 'registry-password'
    value: registryPassword
  }
  {
    name: 'app-key'
    value: appKey
  }
  {
    name: 'db-password'
    value: dbPassword
  }
  {
    name: 'redis-password'
    value: redisPassword
  }
  {
    name: 'kafka-password'
    value: kafkaConnectionString
  }
]

var portalContainerSecrets = concat(infrastructureSecrets, portalApplicationSecrets)
var ingestionContainerSecrets = concat(infrastructureSecrets, ingestionApplicationSecrets)

var commonEnv = [
  { name: 'APP_ENV', value: 'production' }
  { name: 'APP_DEBUG', value: 'false' }
  { name: 'APP_KEY', secretRef: 'app-key' }

  { name: 'DB_CONNECTION', value: 'mysql' }
  { name: 'DB_HOST', value: dbHost }
  { name: 'DB_PORT', value: '3306' }
  { name: 'DB_DATABASE', value: dbDatabase }
  { name: 'DB_USERNAME', value: dbUsername }
  { name: 'DB_PASSWORD', secretRef: 'db-password' }

  { name: 'REDIS_CLIENT', value: 'phpredis' }
  { name: 'REDIS_HOST', value: redisHost }
  { name: 'REDIS_PORT', value: string(redisPort) }
  { name: 'REDIS_PASSWORD', secretRef: 'redis-password' }

  { name: 'KAFKA_BROKERS', value: kafkaBrokers }
  { name: 'KAFKA_SECURITY_PROTOCOL', value: 'SASL_SSL' }
  { name: 'KAFKA_SASL_MECHANISM', value: 'PLAIN' }
  { name: 'KAFKA_SASL_USERNAME', value: '$ConnectionString' }
  { name: 'KAFKA_SASL_PASSWORD', secretRef: 'kafka-password' }
]

var portalApplicationEnv = [
  for setting in items(portalEnvironment): {
    name: setting.key
    value: string(setting.value)
  }
]

var portalApplicationSecretEnv = [
  for secret in items(portalSecrets): {
    name: secret.key
    secretRef: 'portal-${replace(toLower(secret.key), '_', '-')}'
  }
]

var ingestionApplicationEnv = [
  for setting in items(ingestionEnvironment): {
    name: setting.key
    value: string(setting.value)
  }
]

var ingestionApplicationSecretEnv = [
  for secret in items(ingestionSecrets): {
    name: secret.key
    secretRef: 'ingestion-${replace(toLower(secret.key), '_', '-')}'
  }
]

var portalEnv = concat(commonEnv, portalApplicationEnv, portalApplicationSecretEnv, [
  { name: 'APP_URL', value: 'https://${portalCentralDomain}' }
  { name: 'CENTRAL_DOMAINS', value: portalCentralDomain }
])

var ingestionEnv = concat(
  commonEnv,
  ingestionApplicationEnv,
  ingestionApplicationSecretEnv,
  [
    { name: 'APP_URL', value: 'https://${ingestionDomain}' }
    { name: 'KAFKA_TOPIC_EVENTS', value: 'aftermath-events' }
    { name: 'KAFKA_TOPIC_TRACES', value: 'aftermath-traces' }
  ]
)

resource portal 'Microsoft.App/containerApps@2025-01-01' = {
  name: '${prefix}-${environment}-portal'
  location: location
  identity: {
    type: 'SystemAssigned'
  }
  properties: {
    managedEnvironmentId: containerEnvironmentId
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: 80
        transport: 'auto'
        allowInsecure: false
      }
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: portalContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'portal'
          image: portalImage
          env: portalEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 3
      }
    }
  }
}

resource ingestion 'Microsoft.App/containerApps@2025-01-01' = {
  name: '${prefix}-${environment}-ingestion'
  location: location
  properties: {
    managedEnvironmentId: containerEnvironmentId
    configuration: {
      activeRevisionsMode: 'Single'
      ingress: {
        external: true
        targetPort: 80
        transport: 'auto'
        allowInsecure: false
      }
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: ingestionContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'ingestion'
          image: ingestionImage
          env: ingestionEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 5
      }
    }
  }
}

resource eventConsumer 'Microsoft.App/containerApps@2025-01-01' = {
  name: '${prefix}-${environment}-event-consumer'
  location: location
  properties: {
    managedEnvironmentId: containerEnvironmentId
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: portalContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'event-consumer'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'kafka:consume-events' ]
          env: portalEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

resource traceConsumer 'Microsoft.App/containerApps@2025-01-01' = {
  name: '${prefix}-${environment}-trace-consumer'
  location: location
  properties: {
    managedEnvironmentId: containerEnvironmentId
    configuration: {
      activeRevisionsMode: 'Single'
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: portalContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'trace-consumer'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'kafka:consume-traces' ]
          env: portalEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
      scale: {
        minReplicas: 1
        maxReplicas: 1
      }
    }
  }
}

resource migrationJob 'Microsoft.App/jobs@2025-01-01' = {
  name: '${prefix}-${environment}-migrate'
  location: location
  properties: {
    environmentId: containerEnvironmentId
    configuration: {
      triggerType: 'Manual'
      replicaTimeout: 1800
      replicaRetryLimit: 1
      manualTriggerConfig: {
        parallelism: 1
        replicaCompletionCount: 1
      }
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: portalContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'migrate'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'migrate', '--force' ]
          env: portalEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
    }
  }
}

resource tenantMigrationJob 'Microsoft.App/jobs@2025-01-01' = {
  name: '${prefix}-${environment}-tenants-migrate'
  location: location
  properties: {
    environmentId: containerEnvironmentId
    configuration: {
      triggerType: 'Manual'
      replicaTimeout: 1800
      replicaRetryLimit: 1
      manualTriggerConfig: {
        parallelism: 1
        replicaCompletionCount: 1
      }
      registries: [
        {
          server: registryServer
          username: registryUsername
          passwordSecretRef: 'registry-password'
        }
      ]
      secrets: portalContainerSecrets
    }
    template: {
      containers: [
        {
          name: 'tenants-migrate'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'tenants:migrate' ]
          env: portalEnv
          resources: {
            cpu: json('0.5')
            memory: '1Gi'
          }
        }
      ]
    }
  }
}

output portalFqdn string = portal.properties.configuration.ingress.fqdn
output ingestionFqdn string = ingestion.properties.configuration.ingress.fqdn
