# ADR 0002 — Entorno de workloads y RBAC acotado

- Estado: aceptado
- Fecha: 2026-12-13

## Contexto
El repo `supply-chain` necesita publicar imágenes en el ACR y desplegar/medir workloads en Container Apps. Los benchmarks consumen recursos y deben poder crearse y destruirse sin tocar la base de la plataforma.

## Decisión
1. `platform` aprovisiona un RG de workloads (`rg-sf-dev-eus2-wl`) con Log Analytics (tope 1 GB/día, 30 días), un Container Apps environment solo con perfil **Consumption** y una identidad administrada con **AcrPull** para que las apps hagan pull sin credenciales.
2. El service principal de `supply-chain` recibe lo mínimo: **AcrPush** sobre el ACR y **Contributor + Monitoring Reader + Log Analytics Reader** solo sobre el RG de workloads. No tiene acceso a la suscripción.
3. Para que el Deployment Stack cree esos role assignments, el SP de `platform` recibe **Role Based Access Control Administrator con condición ABAC**: solo puede asignar/borrar AcrPull, AcrPush, Contributor, Monitoring Reader y Log Analytics Reader, y solo a ServicePrincipals.
4. El object ID del SP de `supply-chain` entra como variable de repo `SUPPLY_CHAIN_PRINCIPAL_ID` (no es secreto) y se lee con `readEnvironmentVariable` en el `.bicepparam`.

## Consecuencias
- Riesgo residual: `platform` mantiene Contributor sobre la suscripción; la condición limita la escalada vía RBAC pero no el resto de acciones de Contributor. Se revisará con RG-scope cuando el alcance estabilice.
- Un compromiso del workflow `bench` queda acotado al RG de workloads y al push de imágenes.
