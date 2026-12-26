# 0007: un perfil ligero para equipos pequeños

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

En un MacBook Pro de 2017 (2 núcleos, 16 GB) la plataforma completa agotaba la memoria. Kubernetes mataba procesos sanos porque respondían tarde a sus comprobaciones.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Exigir un equipo grande | Un solo camino | Casi nadie podría levantarlo |
| Menos nodos o menos réplicas | Ahorra algo | Elimina justo lo que se quiere demostrar |
| Quitar lo accesorio | Mantiene los fallos y la recuperación | Dos configuraciones |

## Decisión

`PROFILE=lite` no instala Loki, Alloy, metrics-server, Chaos Mesh, Grafana ni la interfaz de Argo CD. Mantiene 4 nodos, 3 PostgreSQL, el canary y Prometheus. Lo que falte se pide con `EXTRA=[chaos-mesh]`.

## Consecuencias

- Sin metrics-server, el escalado automático queda en su mínimo de 3 copias.
- Las latencias medidas en `lite` reflejan el portátil, no el diseño. Hay que repetirlas en un equipo mayor.
