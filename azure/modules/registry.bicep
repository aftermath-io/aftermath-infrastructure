param location string
param registryName string

resource registry 'Microsoft.ContainerRegistry/registries@2023-07-01' = {
  name: registryName
  location: location
  sku: {
    name: 'Basic'
  }
  properties: {
    adminUserEnabled: true
    publicNetworkAccess: 'Enabled'
  }
}

var credentials = registry.listCredentials()

output loginServer string = registry.properties.loginServer
output username string = credentials.username
@secure()
output password string = credentials.passwords[0].value
