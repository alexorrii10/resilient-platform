# 0001: impedir reservas dobles en PostgreSQL

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Hay varias copias de la API. Dos personas pueden pedir el mismo hueco en el mismo instante y solo una debe conseguirlo.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Consultar y luego insertar | Fácil de leer | Tiene una condición de carrera: entre la consulta y la inserción cabe otra petición |
| Bloqueo distribuido (Redis) | Funciona con varias copias | Otra pieza que puede fallar, y un bloqueo caducado permite duplicados |
| Aislamiento serializable | Correcto sin restricciones | Más reintentos, y un acceso fuera de la API se lo salta |
| Restricción de exclusión | La base de datos lo garantiza siempre | Hay que conocer `btree_gist` y los rangos |

## Decisión

Restricción `EXCLUDE USING gist` sobre recurso y rango horario. Además, la API bloquea la fila del recurso antes de insertar.

La garantía es la restricción. El bloqueo solo ordena la cola: sin él, varias inserciones simultáneas se esperan entre sí y PostgreSQL puede abortar alguna por interbloqueo.

## Consecuencias

- La prueba con 50 peticiones simultáneas da siempre 1 reserva y 49 respuestas `409`.
- Las escrituras sobre **un mismo recurso** van en fila. Con recursos distintos no se molestan.
- Cambiaría de opinión si un solo recurso recibiera cientos de escrituras por segundo.
