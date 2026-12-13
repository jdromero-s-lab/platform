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

  # RBAC Administrator con condición (ADR 0002): puede crear/borrar role assignments solo de
  # AcrPull, AcrPush, Contributor, Monitoring Reader y Log Analytics Reader, y solo para ServicePrincipals.
  $rbacAdmin = 'f58310d9-a9f6-439a-9e8d-f62e7b41a168'
  $allowed = '7f951dda-4ed3-4680-a7ca-43fe172d538d, 8311e382-0749-4cb8-b61a-304f252e45ec, b24988ac-6180-42a0-ab88-20f7382dd24c, 43d0d8ad-25c7-4714-9337-8ba259a9fe05, 73c42c96-874c-492b-b04d-ab87d138a893'
  $req = "@Request[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$allowed} AND @Request[Microsoft.Authorization/roleAssignments:PrincipalType] StringEqualsIgnoreCase 'ServicePrincipal'"
  $res = "@Resource[Microsoft.Authorization/roleAssignments:RoleDefinitionId] ForAnyOfAnyValues:GuidEquals {$allowed} AND @Resource[Microsoft.Authorization/roleAssignments:PrincipalType] StringEqualsIgnoreCase 'ServicePrincipal'"
  $cond = "((!(ActionMatches{'Microsoft.Authorization/roleAssignments/write'})) OR ($req)) AND ((!(ActionMatches{'Microsoft.Authorization/roleAssignments/delete'})) OR ($res))"
  $hasAdmin = az role assignment list --assignee $appId --scope $scope --role $rbacAdmin --query '[0].id' -o tsv
  if (-not $hasAdmin) {
    # --condition emite una advertencia "preview" por stderr; no debe tratarse como error.
    $ErrorActionPreference = 'Continue'
    az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
      --role $rbacAdmin --scope $scope --condition $cond --condition-version 2.0 2>$null | Out-Null
    $code = $LASTEXITCODE
    $ErrorActionPreference = 'Stop'
    if ($code -ne 0) { throw 'No se pudo crear la asignación RBAC Administrator con condición.' }
  }
}

# GitHub: variables de repo (no son secretos)
gh variable set AZURE_CLIENT_ID       --repo $Repo --body $appId
gh variable set AZURE_TENANT_ID       --repo $Repo --body $sub.tenant
gh variable set AZURE_SUBSCRIPTION_ID --repo $Repo --body $sub.id

Write-Host "Listo. clientId=$appId  principalObjectId=$spId"
[pscustomobject]@{ ClientId = $appId; PrincipalId = $spId }
