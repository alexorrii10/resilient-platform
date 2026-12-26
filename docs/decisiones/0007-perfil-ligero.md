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

`PROFILE=lite` no instala Loki, Alloy, Chaos Mesh, Grafana ni la interfaz de Argo CD. Usa 3 nodos en vez de 4 (el control plane también ejecuta aplicaciones) y mantiene 3 PostgreSQL, el canary y Prometheus. En este perfil los experimentos de red (4 y 5) usan `netem` e `iptables` directamente en la red de cada Pod, que es lo que hace Chaos Mesh por debajo.

## Consecuencias

- Las latencias medidas en `lite` reflejan el portátil, no el diseño. Hay que repetirlas en un equipo mayor.
- Probé a añadir solo Chaos Mesh al perfil `lite` y no cupo: el API server subió a 1,9 GB, la carga llegó a 42 con 4 hilos y `controller-manager`, Argo Rollouts y el operador de PostgreSQL perdieron su lease y se reiniciaron en bucle. Mientras tanto nadie repuso una réplica borrada. Las mediciones de ese rato se descartaron.
- Durante los experimentos se pausa Argo CD, salvo en el 6 y el 7, que lo necesitan.
- Con 4 nodos, la instalación desde cero no terminaba. El API server respondía tarde, las sondas de 1 segundo fallaban, los operadores se reiniciaban y, al arrancar, lo cargaban aún más. Por eso `lite` instala los componentes de uno en uno, limita las peticiones de Argo CD, da más margen a las sondas y desactiva la elección de líder donde solo hay una copia.
