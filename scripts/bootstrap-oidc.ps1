<#
  Bootstrap idempotente de identidad OIDC para un repo de GitHub -> Azure.
  - Crea app registration + service principal en Entra ID.
  - Credenciales federadas SOLO por environment (el subject usa IDs inmutables, que es el
    formato que GitHub emite en esta org: repo:<owner>@<ownerId>/<repo>@<repoId>:environment:<env>).
  - Elimina credenciales federadas que ya no estén en la lista deseada.
  - Opcional: Contributor sobre la suscripción (-GrantPlatformRoles, solo para el repo platform).
  - Configura variables de repo AZURE_CLIENT_ID / AZURE_TENANT_ID / AZURE_SUBSCRIPTION_ID.
  Los environments y la seguridad del repo se configuran con harden-repo.ps1.
  Requisitos: az login, gh auth login (scopes repo, workflow), permisos para crear app registrations.
#>
[CmdletBinding()]
param(
  [string]$Repo = 'jdromero-s-lab/platform',
  [string]$AppName = 'sp-gh-jdromero-s-lab-platform',
  [string[]]$Environments = @('dev'),
  [switch]$GrantPlatformRoles
)
$ErrorActionPreference = 'Stop'

$sub = az account show --query '{id:id,tenant:tenantId}' -o json | ConvertFrom-Json
Write-Host "Suscripción: $($sub.id)  Tenant: $($sub.tenant)"

# IDs inmutables del repo (GitHub los incluye en el subject del token OIDC)
$gh = gh api "repos/$Repo" --jq '[.owner.login,.owner.id,.name,.id]|@tsv'
$ownerLogin, $ownerId, $repoName, $repoId = $gh -split "`t"
$subjectPrefix = "repo:${ownerLogin}@${ownerId}/${repoName}@${repoId}"

# App registration + service principal
$appId = az ad app list --display-name $AppName --query '[0].appId' -o tsv
if (-not $appId) { $appId = az ad app create --display-name $AppName --query appId -o tsv }
$spId = az ad sp list --filter "appId eq '$appId'" --query '[0].id' -o tsv
if (-not $spId) { $spId = az ad sp create --id $appId --query id -o tsv }

# Federated credentials: solo por environment, y se podan las que sobran
$desired = @{}
foreach ($e in $Environments) { $desired["env-$e"] = "${subjectPrefix}:environment:$e" }
$current = az ad app federated-credential list --id $appId --query '[].{n:name,s:subject}' -o json | ConvertFrom-Json
foreach ($c in @($current)) {
  if (-not $desired.ContainsKey($c.n) -or $desired[$c.n] -ne $c.s) {
    az ad app federated-credential delete --id $appId --federated-credential-id $c.n | Out-Null
  }
}
$existing = @(az ad app federated-credential list --id $appId --query '[].name' -o tsv)
foreach ($name in $desired.Keys) {
  if ($existing -contains $name) { continue }
  $body = @{ name = $name; issuer = 'https://token.actions.githubusercontent.com'
             subject = $desired[$name]; audiences = @('api://AzureADTokenExchange') } | ConvertTo-Json -Compress
  $tmp = New-TemporaryFile
  [IO.File]::WriteAllText($tmp, $body, (New-Object System.Text.UTF8Encoding($false)))
  az ad app federated-credential create --id $appId --parameters "@$tmp" | Out-Null
  Remove-Item $tmp
}

# Rol sobre la suscripción (solo platform)
if ($GrantPlatformRoles) {
  $scope = "/subscriptions/$($sub.id)"
  $has = az role assignment list --assignee $appId --scope $scope --role Contributor --query '[0].id' -o tsv
  if (-not $has) {
    az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
      --role Contributor --scope $scope | Out-Null
  }
}

# GitHub: variables de repo (no son secretos)
gh variable set AZURE_CLIENT_ID       --repo $Repo --body $appId
gh variable set AZURE_TENANT_ID       --repo $Repo --body $sub.tenant
gh variable set AZURE_SUBSCRIPTION_ID --repo $Repo --body $sub.id

Write-Host "Listo. clientId=$appId  principalObjectId=$spId"
[pscustomobject]@{ ClientId = $appId; PrincipalId = $spId }
