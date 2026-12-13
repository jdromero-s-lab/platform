targetScope = 'subscription'

@description('Prefijo corto de la organización/laboratorio.')
@minLength(2)
@maxLength(6)
param prefix string

@description('Nombre del ambiente.')
@allowed([
  'dev'
])
param env string

@description('Región de Azure.')
param location string

@description('Abreviatura de región usada en nombres (p.ej. eus2).')
param locationShort string

@description('Tags obligatorios de gobierno.')
param tags object

var baseName = '${prefix}-${env}-${locationShort}'
var allTags = union(tags, {
  env: env
  managedBy: 'bicep-stack'
  repo: 'jdromero-s-lab/platform'
})

resource rg 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: 'rg-${baseName}'
  location: location
  tags: allTags
}

module acr 'modules/acr.bicep' = {
  name: 'acr'
  scope: rg
  params: {
    name: take('acr${prefix}${env}${locationShort}${uniqueString(subscription().id)}', 50)
    location: location
    tags: allTags
  }
}

output resourceGroupName string = rg.name
output acrName string = acr.outputs.name
output acrLoginServer string = acr.outputs.loginServer
