<#
  Bootstrap único e idempotente: crea la identidad de Entra ID para GitHub Actions (OIDC),
  asigna Contributor sobre la suscripción activa y configura variables/environment en GitHub.
  Requisitos: az login, gh auth login (scopes repo, workflow), permisos para crear app registrations.
#>
[CmdletBinding()]
param(
  [string]$Repo = 'jdromero-s-lab/platform',
  [string]$AppName = 'sp-gh-jdromero-s-lab-platform',
  [string[]]$Environments = @('dev')
)
$ErrorActionPreference = 'Stop'

$sub = az account show --query '{id:id,tenant:tenantId}' -o json | ConvertFrom-Json
Write-Host "Suscripción: $($sub.id)  Tenant: $($sub.tenant)"

# App registration + service principal
$appId = az ad app list --display-name $AppName --query '[0].appId' -o tsv
if (-not $appId) { $appId = az ad app create --display-name $AppName --query appId -o tsv }
$spId = az ad sp list --filter "appId eq '$appId'" --query '[0].id' -o tsv
if (-not $spId) { az ad sp create --id $appId | Out-Null }

# Federated credentials
# Repo público: solo se federa por environment (protegido: revisor + solo rama main).
# Sin credencial para pull_request ni ramas arbitrarias.
$subjects = @{}
foreach ($e in $Environments) { $subjects["env-$e"] = "repo:${Repo}:environment:$e" }
$existing = az ad app federated-credential list --id $appId --query '[].name' -o tsv
foreach ($name in $subjects.Keys) {
  if ($existing -contains $name) { continue }
  $body = @{ name = $name; issuer = 'https://token.actions.githubusercontent.com'
             subject = $subjects[$name]; audiences = @('api://AzureADTokenExchange') } | ConvertTo-Json -Compress
  $tmp = New-TemporaryFile
  Set-Content -Path $tmp -Value $body -Encoding utf8
  az ad app federated-credential create --id $appId --parameters "@$tmp" | Out-Null
  Remove-Item $tmp
}

# Rol sobre la suscripción
$scope = "/subscriptions/$($sub.id)"
$has = az role assignment list --assignee $appId --scope $scope --role Contributor --query '[0].id' -o tsv
if (-not $has) {
  az role assignment create --assignee $appId --role Contributor --scope $scope | Out-Null
}

# GitHub: variables y environments
gh variable set AZURE_CLIENT_ID       --repo $Repo --body $appId
gh variable set AZURE_TENANT_ID       --repo $Repo --body $sub.tenant
gh variable set AZURE_SUBSCRIPTION_ID --repo $Repo --body $sub.id

# Environments protegidos: revisor requerido (quien ejecuta) + solo despliega desde main.
$me = gh api user --jq '.id'
foreach ($e in $Environments) {
  $cfg = @{
    reviewers = @(@{ type = 'User'; id = [int]$me })
    deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true }
  } | ConvertTo-Json -Depth 5 -Compress
  # Archivos UTF-8 sin BOM: en Windows PowerShell 5.1 los pipes a gh rompen el JSON.
  $f1 = New-TemporaryFile; $f2 = New-TemporaryFile
  $utf8 = New-Object System.Text.UTF8Encoding($false)
  [IO.File]::WriteAllText($f1, $cfg, $utf8)
  [IO.File]::WriteAllText($f2, '{"name":"main","type":"branch"}', $utf8)
  gh api -X PUT "repos/$Repo/environments/$e" --input $f1 | Out-Null
  $pol = gh api "repos/$Repo/environments/$e/deployment-branch-policies" --jq '.branch_policies[].name'
  if ($pol -notcontains 'main') {
    gh api -X POST "repos/$Repo/environments/$e/deployment-branch-policies" --input $f2 | Out-Null
  }
  Remove-Item $f1, $f2
}

Write-Host "Listo. clientId=$appId"
