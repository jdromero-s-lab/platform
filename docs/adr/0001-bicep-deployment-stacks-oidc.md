# ADR 0001 — Bicep + Deployment Stacks + OIDC

- Estado: aceptado
- Fecha: 2026-12-13

## Contexto
El repo `platform` aprovisiona la base de la software factory (RG + ACR Basic) y debe poder levantarse y bajarse bajo demanda desde GitHub Actions.

## Decisión
1. **Bicep** como IaC (nativo Azure, sin backend de estado que operar).
2. **Deployment Stacks** a nivel suscripción: `up` = `az stack sub create`, `down` = `az stack sub delete --action-on-unmanage deleteAll`. Da un teardown determinista de todo lo gestionado.
3. **OIDC federado** (sin secretos de larga duración). Una única credencial federada por `environment:<env>`; el environment exige revisor y solo admite la rama `main`. No hay credencial para `pull_request` ni ramas arbitrarias.
6. **Repo público** (decisión del usuario; en plan Free los repos privados no tienen environments ni reglas de rama). Mitigaciones: sin secretos en el repo (IDs solo en variables), CI de PRs sin credenciales de Azure, aprobación de workflows de forks, token por defecto de solo lectura, secret scanning + push protection, ruleset en `main` (sin force-push ni borrado).
4. Región `eastus2`, prefijo `sf`; nombres `rg-sf-<env>-eus2`, ACR con sufijo `uniqueString` por unicidad global.
5. Gobierno inicial: tags obligatorios, linter estricto, what-if en PR, confirmación explícita para `down`.

## Consecuencias
- Contributor a nivel suscripción es amplio; se acotará (RG-scope / roles mínimos) cuando el alcance crezca.
- El ACR Basic no soporta private link ni geo-replicación; se revisará el SKU cuando haya requisitos no funcionales que lo exijan.
