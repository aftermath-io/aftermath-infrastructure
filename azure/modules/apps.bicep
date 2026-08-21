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

var commonSecrets = [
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
        targetPort: 8080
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
      secrets: commonSecrets
    }
    template: {
      containers: [
        {
          name: 'portal'
          image: portalImage
          env: commonEnv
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
        targetPort: 8080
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
      secrets: commonSecrets
    }
    template: {
      containers: [
        {
          name: 'ingestion'
          image: ingestionImage
          env: concat(commonEnv, [
            { name: 'KAFKA_TOPIC_EVENTS', value: 'aftermath-events' }
            { name: 'KAFKA_TOPIC_TRACES', value: 'aftermath-traces' }
          ])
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
      secrets: commonSecrets
    }
    template: {
      containers: [
        {
          name: 'event-consumer'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'kafka:consume-events' ]
          env: commonEnv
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
      secrets: commonSecrets
    }
    template: {
      containers: [
        {
          name: 'trace-consumer'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'kafka:consume-traces' ]
          env: commonEnv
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
      secrets: commonSecrets
    }
    template: {
      containers: [
        {
          name: 'migrate'
          image: portalImage
          command: [ 'php' ]
          args: [ 'artisan', 'migrate', '--force' ]
          env: commonEnv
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
