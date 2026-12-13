targetScope = 'resourceGroup'

// Asigna roles built-in a un principal sobre el resource group donde se despliega este módulo.
@description('Object ID del principal (service principal / managed identity).')
param principalId string

@description('GUIDs de definiciones de rol built-in a asignar.')
param roleDefinitionIds array

@description('Nombre del ACR existente en este RG; si se informa, los roles se asignan sobre el ACR y no sobre el RG.')
param acrName string = ''

resource acr 'Microsoft.ContainerRegistry/registries@2025-04-01' existing = if (!empty(acrName)) {
  name: acrName
}

resource onAcr 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for roleId in roleDefinitionIds: if (!empty(acrName)) {
  name: guid(acr.id, principalId, roleId)
  scope: acr
  properties: {
    principalId: principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleId)
  }
}]

resource onRg 'Microsoft.Authorization/roleAssignments@2022-04-01' = [for roleId in roleDefinitionIds: if (empty(acrName)) {
  name: guid(resourceGroup().id, principalId, roleId)
  properties: {
    principalId: principalId
    principalType: 'ServicePrincipal'
    roleDefinitionId: subscriptionResourceId('Microsoft.Authorization/roleDefinitions', roleId)
  }
}]
