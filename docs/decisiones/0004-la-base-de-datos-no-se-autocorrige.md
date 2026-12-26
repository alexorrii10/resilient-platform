# 0004: Argo CD no recrea ni borra la base de datos

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Argo CD corrige cualquier diferencia con Git. Si alguien borra el clúster de PostgreSQL, lo volvería a crear según Git: **vacío**. La API funcionaría, las alertas callarían y los datos no estarían.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Autocorrección para todo | Uniforme | Convierte un borrado en una base de datos vacía que parece sana |
| Sin autocorrección ni borrado en la base de datos | El desastre se ve | Un cambio manual en el clúster no se deshace solo |
| Base de datos fuera de GitOps | Aislada | Dos formas de desplegar |

## Decisión

La aplicación `database` lleva `selfHeal: false` y `prune: false`. Restaurar es un cambio en Git: el entorno pasa a usar `recovery-local`, que arranca desde la copia.

## Consecuencias

- La restauración queda registrada y se revisa como cualquier cambio.
- El clúster restaurado archiva con otro nombre (`db-restored`), para no escribir encima de la copia de la que ha salido.
- Los cambios manuales aparecen como `OutOfSync` y hay que mirarlos.
