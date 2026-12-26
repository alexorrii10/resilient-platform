# 0008: la API no se retira cuando falla la base de datos

- **Fecha:** 2026-12-26
- **Estado:** aceptada. Sustituye al diseño inicial de `/readyz`

## Problema

Al borrar la primaria (prueba 3), PostgreSQL volvía a aceptar escrituras a los 46 s, pero la API seguía fallando hasta los 65-80 s. Además fallaban **todas las lecturas**, con dos réplicas sanas al lado.

Había dos causas:
1. `/readyz` consultaba la base de datos. Las tres copias la comparten, así que las tres dejaban de recibir tráfico a la vez.
2. El grupo de conexiones duplica la espera tras cada intento fallido. Con la nueva primaria ya lista, aún dormía.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| `/readyz` consulta la base de datos | Refleja si puede escribir | Convierte un fallo parcial en total |
| `/readyz` solo la exige al arrancar | Una versión mal configurada no recibe tráfico, y un relevo no retira a nadie | Un Pod aislado de la red sigue recibiendo peticiones |
| `/readyz` no la mira nunca | Lo más simple | Un despliegue con mala contraseña parecería sano |

## Decisión

Listo desde la primera conexión y para siempre. Las lecturas pasan a las réplicas mientras la primaria no responde, con la cabecera `x-data-source: replica`. El grupo de conexiones se rinde a los 3 s, y la siguiente petición provoca un intento nuevo.

## Consecuencias

- Una lectura desde réplica puede ir algo por detrás. Para consultar huecos es aceptable: la restricción de PostgreSQL sigue impidiendo la doble reserva.
- Si un solo Pod pierde la red, falla él y no se retira solo. Lo delata el panel de errores por Pod.
