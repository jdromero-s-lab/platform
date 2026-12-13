# platform

Repositorio que aprovisiona la plataforma de la software factory del laboratorio (Azure).

Alcance actual: Resource Group + Azure Container Registry (Basic) en `eastus2`.

## Estructura
- `infra/main.bicep` — scope suscripción: RG + ACR (`infra/modules/acr.bicep`).
- `infra/env/<env>.bicepparam` — parámetros por ambiente.
- `.github/workflows/` — `env-up`, `env-down`, `ci`, y `_stack` (reusable).
- `scripts/bootstrap-oidc.ps1` — configuración única de OIDC.
- `docs/adr/` — decisiones de arquitectura.

## Bootstrap (una sola vez)
```powershell
az login
gh auth login
./scripts/bootstrap-oidc.ps1
```
Crea la app/SP en Entra ID, una credencial federada por environment, rol Contributor, las variables `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`, `AZURE_SUBSCRIPTION_ID` y el environment `dev` protegido (revisor requerido, solo rama `main`).

## Levantar / bajar
```bash
gh workflow run env-up.yml   -f environment=dev
gh workflow run env-down.yml -f environment=dev -f confirm=dev
```
Up crea/actualiza el Deployment Stack `stk-sf-dev-eus2`; down lo elimina junto con todos los recursos que gestiona.

## Validación local
```bash
az bicep lint --file infra/main.bicep
az deployment sub what-if -l eastus2 -f infra/main.bicep -p infra/env/dev.bicepparam
```
