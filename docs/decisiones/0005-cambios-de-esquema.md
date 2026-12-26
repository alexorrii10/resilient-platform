# 0005: ampliar primero, contraer después

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Durante un canary hay dos versiones de la API sobre la misma base de datos. Un cambio de esquema tiene que servir a las dos, y también a la anterior si la nueva se retira.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| Parar, migrar y arrancar | Simple | Corte de servicio |
| Migrar y desplegar a la vez | Un solo paso | Renombrar una columna rompe la versión antigua al momento |
| Ampliar y contraer | Sin corte, y se puede volver atrás | Varias entregas para un solo cambio |

## Decisión

Para renombrar `customer_name` harían falta cuatro entregas: añadir la columna nueva, escribir en las dos, leer de la nueva y borrar la antigua cuando ninguna versión la use.

Las migraciones corren antes de cada entrega y solo pueden **ampliar**. Se usa `lock_timeout` corto y `CREATE INDEX CONCURRENTLY` para no bloquear escrituras.

## Consecuencias

- Retirar una versión no exige deshacer la migración.
- `migrate.py` ejecuta cada archivo dentro de una transacción, y `CONCURRENTLY` no lo admite. Hoy ese índice se lanza aparte, como hace la prueba 8. Es una limitación conocida.
