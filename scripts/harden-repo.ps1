<#
  Endurece un repo público de GitHub (idempotente):
  - secret scanning + push protection
  - GITHUB_TOKEN de solo lectura por defecto, sin aprobar PRs
  - aprobación de workflows de cualquier colaborador externo
  - ruleset en la rama por defecto (sin borrado ni force-push)
  - environments con política de rama main y, opcionalmente, revisor requerido
  Uso: ./harden-repo.ps1 -Repo org/repo -Environments build,bench -ReviewedEnvironments bench
#>
[CmdletBinding()]
param(
  [Parameter(Mandatory)][string]$Repo,
  [string[]]$Environments = @(),
  [string[]]$ReviewedEnvironments = @()
)
$ErrorActionPreference = 'Stop'
$utf8 = New-Object System.Text.UTF8Encoding($false)

# gh api con cuerpo JSON: archivo UTF-8 sin BOM (los pipes rompen el JSON en PowerShell 5.1)
function Invoke-GhJson([string]$Method, [string]$Path, [string]$Json) {
  $f = New-TemporaryFile
  try {
    [IO.File]::WriteAllText($f, $Json, $utf8)
    gh api -X $Method $Path --input $f | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "gh api $Method $Path falló" }
  } finally { Remove-Item $f -ErrorAction SilentlyContinue }
}

gh repo edit $Repo --enable-secret-scanning --enable-secret-scanning-push-protection `
  --delete-branch-on-merge --enable-wiki=false --enable-projects=false | Out-Null

Invoke-GhJson PUT "repos/$Repo/actions/permissions/workflow" '{"default_workflow_permissions":"read","can_approve_pull_request_reviews":false}'
Invoke-GhJson PUT "repos/$Repo/actions/permissions/fork-pr-contributor-approval" '{"approval_policy":"all_external_contributors"}'

$rs = @(gh api "repos/$Repo/rulesets" --jq '.[].name')
if ($rs -notcontains 'protect-main') {
  Invoke-GhJson POST "repos/$Repo/rulesets" '{"name":"protect-main","target":"branch","enforcement":"active","conditions":{"ref_name":{"include":["~DEFAULT_BRANCH"],"exclude":[]}},"rules":[{"type":"deletion"},{"type":"non_fast_forward"}]}'
}

$me = [int](gh api user --jq '.id')
foreach ($e in $Environments) {
  $reviewers = @()
  if ($ReviewedEnvironments -contains $e) { $reviewers = @(@{ type = 'User'; id = $me }) }
  $cfg = @{ reviewers = $reviewers
            deployment_branch_policy = @{ protected_branches = $false; custom_branch_policies = $true } } |
         ConvertTo-Json -Depth 5 -Compress
  Invoke-GhJson PUT "repos/$Repo/environments/$e" $cfg
  $pol = @(gh api "repos/$Repo/environments/$e/deployment-branch-policies" --jq '.branch_policies[].name')
  if ($pol -notcontains 'main') {
    Invoke-GhJson POST "repos/$Repo/environments/$e/deployment-branch-policies" '{"name":"main","type":"branch"}'
  }
}
Write-Host "Repo $Repo endurecido."
