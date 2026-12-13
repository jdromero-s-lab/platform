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

@description('Object ID del service principal del repo supply-chain. Vacío = no se asignan sus roles.')
param supplyChainPrincipalId string = ''

var baseName = '${prefix}-${env}-${locationShort}'
var allTags = union(tags, {
  env: env
  managedBy: 'bicep-stack'
  repo: 'jdromero-s-lab/platform'
})

// Roles built-in (GUIDs fijos de Azure)
var roles = {
  acrPull: '7f951dda-4ed3-4680-a7ca-43fe172d538d'
  acrPush: '8311e382-0749-4cb8-b61a-304f252e45ec'
  contributor: 'b24988ac-6180-42a0-ab88-20f7382dd24c'
  monitoringReader: '43d0d8ad-25c7-4714-9337-8ba259a9fe05'
  logAnalyticsReader: '73c42c96-874c-492b-b04d-ab87d138a893'
}

resource rg 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: 'rg-${baseName}'
  location: location
  tags: allTags
}

// RG donde viven los workloads de laboratorio (benchmarks, apps de prueba) y su entorno compartido.
resource rgWl 'Microsoft.Resources/resourceGroups@2025-04-01' = {
  name: 'rg-${baseName}-wl'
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

module workloads 'modules/workloads.bicep' = {
  name: 'workloads'
  scope: rgWl
  params: {
    baseName: baseName
    location: location
    tags: allTags
  }
}

// Las apps hacen pull del ACR con una identidad administrada (sin credenciales).
module acrPullRole 'modules/roles.bicep' = {
  name: 'role-acrpull-apps'
  scope: rg
  params: {
    principalId: workloads.outputs.acrPullPrincipalId
    roleDefinitionIds: [roles.acrPull]
    acrName: acr.outputs.name
  }
}

// El pipeline de supply-chain publica imágenes (AcrPush) y despliega/mide en el RG de workloads.
module scAcrRole 'modules/roles.bicep' = if (!empty(supplyChainPrincipalId)) {
  name: 'role-supplychain-acr'
  scope: rg
  params: {
    principalId: supplyChainPrincipalId
    roleDefinitionIds: [roles.acrPush]
    acrName: acr.outputs.name
  }
}

module scWlRoles 'modules/roles.bicep' = if (!empty(supplyChainPrincipalId)) {
  name: 'role-supplychain-wl'
  scope: rgWl
  params: {
    principalId: supplyChainPrincipalId
    roleDefinitionIds: [
      roles.contributor
      roles.monitoringReader
      roles.logAnalyticsReader
    ]
  }
}

output resourceGroupName string = rg.name
output workloadsResourceGroupName string = rgWl.name
output acrName string = acr.outputs.name
output acrLoginServer string = acr.outputs.loginServer
output caeId string = workloads.outputs.caeId
output caeName string = workloads.outputs.caeName
output lawId string = workloads.outputs.lawId
output lawName string = workloads.outputs.lawName
output lawCustomerId string = workloads.outputs.lawCustomerId
output acrPullIdentityId string = workloads.outputs.acrPullIdentityId
