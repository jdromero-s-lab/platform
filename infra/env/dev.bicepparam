using '../main.bicep'

param prefix = 'sf'
param env = 'dev'
param location = 'eastus2'
param locationShort = 'eus2'
param tags = {
  owner: 'jdromero'
  costCenter: 'lab'
}
// Lo inyecta el workflow desde la variable de repo SUPPLY_CHAIN_PRINCIPAL_ID (no es un secreto).
param supplyChainPrincipalId = readEnvironmentVariable('SUPPLY_CHAIN_PRINCIPAL_ID', '')
