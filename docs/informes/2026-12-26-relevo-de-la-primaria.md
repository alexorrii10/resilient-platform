# Incidente: la API tardó más en volver que PostgreSQL

- **Fecha y duración:** 2026-12-26. Tres pruebas de caída, con 80, 72 y 65 segundos hasta el último error (la primera ocupó toda la ventana de medición, así que pudo ser algo más).
- **Impacto:** 592 de 728, 373 de 743 y 413 de 885 peticiones fallidas. Ninguna reserva confirmada se perdió. Entre 1 y 4 reservas por prueba se guardaron sin que el cliente recibiera la respuesta.
- **Cómo se detectó:** prueba de caída número 3, provocada. No hubo usuarios reales.

## Cronología

Primera repetición, en segundos desde que se borró la instancia primaria.

| Segundo | Qué pasó |
|---|---|
| 0 | Se borra el Pod primario |
| 2 | Primer error que ve el cliente |
| 7 | El operador detecta que falta la primaria |
| 11 | Elige a la sustituta |
| 35 | La sustituta obtiene el *lease* que impide que haya dos primarias |
| 46 | PostgreSQL acepta conexiones de escritura |
| 80 | Último error dentro de la ventana de medición |

## Causa

El relevo de PostgreSQL funcionó. Lo que alargó y agravó la caída estaba en la API:

1. **`/readyz` consultaba la base de datos.** Las tres copias comparten esa dependencia, así que Kubernetes las retiró a la vez. También fallaron las lecturas, que dos réplicas sanas podían atender.
2. **El grupo de conexiones duplicaba la espera tras cada intento.** Cuando la nueva primaria ya aceptaba conexiones, seguía dormido.

No se vio antes porque las pruebas de la API usan una sola base de datos que siempre está. Comprobar la base de datos en `/readyz` parece buena práctica hasta que todas las copias dependen de la misma.

## Qué funcionó y qué no

- **Funcionó:** la replicación síncrona (0 reservas perdidas), el relevo sin intervención y la clave de idempotencia para las respuestas que no llegaron.
- **No funcionó:** el objetivo de recuperar la escritura en menos de 60 segundos, y las lecturas durante el relevo.

## Acciones

| Acción | Evita que ocurra / lo detecta antes / reduce el impacto | Hecha |
|---|---|---|
| `/readyz` exige la base de datos solo hasta la primera conexión ([0008](../decisiones/0008-la-api-sobrevive-al-relevo.md)) | Reduce el impacto | Sí |
| Lecturas desde una réplica si la primaria no responde | Reduce el impacto | Sí |
| Reintento de conexión con un máximo de 3 s | Reduce el impacto | Sí |
| Pruebas automáticas de la API sin primaria | Lo detecta antes | Sí |
| Repetir la prueba 3 veces con la corrección | Comprueba la mejora | Sí |

## Resultado de las correcciones

| | Peticiones fallidas | Último error | Reservas perdidas |
|---|---|---|---|
| Antes | 592/728, 373/743, 413/885 | 80, 72 y 65 s | 0 |
| Después | 73/900, 61/903, 61/902 | 45, 40 y 43 s | 0 |

El objetivo (menos de 60 segundos) se cumple. Lo que todavía falla son las escrituras mientras no hay primaria: es lo que se eligió al preferir rechazar una reserva a arriesgarse a perderla.

**Límite de la comparación:** entre las dos tandas también cambió el clúster, de 4 a 3 nodos. La mejora de las lecturas se debe al código, porque antes fallaban todas y ahora las atienden las réplicas. En los segundos hasta el último error no puedo separar las dos causas.
