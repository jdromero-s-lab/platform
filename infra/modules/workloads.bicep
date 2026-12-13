targetScope = 'resourceGroup'

@description('Nombre base, p.ej. sf-dev-eus2.')
param baseName string
param location string = resourceGroup().location
param tags object

@description('Tope diario de ingesta de Log Analytics en GB (control de costo).')
param lawDailyCapGb int = 1

resource law 'Microsoft.OperationalInsights/workspaces@2025-02-01' = {
  name: 'log-${baseName}'
  location: location
  tags: tags
  properties: {
    sku: {
      name: 'PerGB2018'
    }
    retentionInDays: 30
    workspaceCapping: {
      dailyQuotaGb: lawDailyCapGb
    }
  }
}

// Identidad para que las apps hagan pull del ACR sin secretos (AcrPull se asigna en main.bicep).
resource acrPull 'Microsoft.ManagedIdentity/userAssignedIdentities@2024-11-30' = {
  name: 'id-${baseName}-acrpull'
  location: location
  tags: tags
}

// Solo perfil Consumption (decisión del lab): permite hasta 4 vCPU / 8 Gi por réplica.
resource cae 'Microsoft.App/managedEnvironments@2025-01-01' = {
  name: 'cae-${baseName}'
  location: location
  tags: tags
  properties: {
    appLogsConfiguration: {
      destination: 'log-analytics'
      logAnalyticsConfiguration: {
        customerId: law.properties.customerId
        sharedKey: law.listKeys().primarySharedKey
      }
    }
    workloadProfiles: [
      {
        name: 'Consumption'
        workloadProfileType: 'Consumption'
      }
    ]
    zoneRedundant: false
  }
}

output lawId string = law.id
output lawName string = law.name
output lawCustomerId string = law.properties.customerId
output caeId string = cae.id
output caeName string = cae.name
output acrPullIdentityId string = acrPull.id
output acrPullPrincipalId string = acrPull.properties.principalId
