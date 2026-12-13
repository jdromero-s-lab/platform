targetScope = 'resourceGroup'

@description('Nombre globalmente único del ACR (5-50 alfanuméricos).')
@minLength(5)
@maxLength(50)
param name string

param location string = resourceGroup().location

param tags object

resource acr 'Microsoft.ContainerRegistry/registries@2025-04-01' = {
  name: name
  location: location
  tags: tags
  sku: {
    name: 'Basic'
  }
  properties: {
    adminUserEnabled: false
    anonymousPullEnabled: false
    publicNetworkAccess: 'Enabled'
  }
}

output name string = acr.name
output loginServer string = acr.properties.loginServer
output id string = acr.id
