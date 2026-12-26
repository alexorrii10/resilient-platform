# 0002: replicación síncrona obligatoria

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Con replicación asíncrona, si cae la primaria se pierden las últimas reservas ya confirmadas al cliente.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Asíncrona | Más rápida, admite escrituras con un solo nodo | Pierde lo último confirmado |
| Síncrona, preferente | No pierde datos en el caso normal | Si faltan réplicas pasa a asíncrona sin avisar al cliente |
| Síncrona, obligatoria | Cada `201` está en dos discos | Suma un viaje de red a cada escritura y para las escrituras si no queda ninguna réplica |

## Decisión

`method: any, number: 1, dataDurability: required`. Prefiero rechazar una reserva con un `503` a confirmar una que puede desaparecer.

## El detalle que lo podía estropear

No hay `statement_timeout` en las escrituras. Si salta mientras `COMMIT` espera a la réplica, PostgreSQL da la transacción por buena con un simple aviso, y la API devolvería `201` por algo guardado en un solo nodo. El límite de tiempo lo pone la API: si se agota, responde `503` y nunca `201`.

## Consecuencias

- Un `503` no significa "no se ha guardado", sino "no lo sé". Por eso existe `Idempotency-Key`: el cliente repite y recibe la misma reserva.
- Con 3 instancias se puede perder una y seguir escribiendo. Con dos caídas, solo se lee.
