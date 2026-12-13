using '../main.bicep'

param prefix = 'sf'
param env = 'dev'
param location = 'eastus2'
param locationShort = 'eus2'
param tags = {
  owner: 'jdromero'
  costCenter: 'lab'
}
