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

La aplicación `database` **no se sincroniza sola**. `make up` la crea la primera vez y deja una marca en el clúster para no volver a hacerlo. Los cambios posteriores se aplican con `make database`. Restaurar es un cambio en Git: el entorno pasa a usar `recovery-local`, que arranca desde la copia.

### La primera versión de esta decisión estaba mal

Empezó siendo `selfHeal: false` y `prune: false`, con la sincronización automática activa. Parecía suficiente y no lo era: `selfHeal: false` solo impide corregir cambios hechos a mano. Si llega **un commit nuevo**, Argo CD sincroniza igual.

Se descubrió al probar la restauración (prueba 7). Se borró la base de datos, llegó el commit que pedía restaurarla, y Argo CD creó antes una vacía con la configuración antigua. Kubernetes la daba por sana. Ver [el informe](../informes/2026-12-27-restauracion-vacia.md).

## Consecuencias

- La restauración queda registrada y se revisa como cualquier cambio.
- El clúster restaurado archiva con otro nombre (`db-` y la fecha), para no escribir encima de la copia de la que ha salido.
- Los cambios manuales aparecen como `OutOfSync` y hay que mirarlos.
- Nadie recibe un aviso si `make database` se olvida: hay que mirar el estado `OutOfSync`.
