# Incidente: se relevó una base de datos primaria que estaba sana

- **Fecha y duración:** 2026-12-26, prueba 2 (parar un nodo), repetición 1. Errores hasta el segundo 107.
- **Impacto:** 197 de 1.452 peticiones fallidas. Las otras dos repeticiones tuvieron 28 y 7. No se perdió ninguna reserva confirmada.
- **Cómo se detectó:** al preguntarnos por qué una repetición tenía siete veces más errores que las otras.

## Cronología de la repetición 1

| Segundo | Qué pasó |
|---|---|
| 0 | Se para un nodo con copias de la API y una réplica de PostgreSQL. La primaria está en otro nodo |
| 40-50 | Pico de errores: 84 en diez segundos |
| 55 | El operador anota que la primaria no está sana y elige a otra |
| 107 | Último error |

## Causa

**Lo demostrado.** Se repitió la prueba guardando los registros. En la tercera captura, la primaria sana volvió a apagarse sola, esta vez mientras el nodo parado arrancaba de nuevo. Sus registros dicen, por orden: `API server connectivity issue`, `Failed to renew lease`, `Primary should step down`.

CloudNativePG obliga a la primaria a renovar un *lease* en el API server de Kubernetes. Si no puede, se apaga antes de que caduque. Así nunca hay dos primarias aceptando reservas a la vez.

**Lo que se supone.** Creemos que en la repetición 1 pasó lo mismo, porque el operador la vio dejar de estar lista en plena caída de un nodo. No está demostrado: el registro de aquella primaria se perdió al reiniciarse.

## Qué funcionó y qué no

- **Funcionó:** la protección contra dos primarias, y el relevo posterior.
- **No funcionó:** hay un solo API server, y comparte dos núcleos con todo lo demás. Si se atasca unos 10 segundos, cae también una base de datos que no tenía ningún problema.

## Acciones

| Acción | Evita que ocurra / lo detecta antes / reduce el impacto | Hecha |
|---|---|---|
| Contarlo como límite en el README: la base de datos depende del API server | Reduce el impacto | Sí |
| Usar en producción un control plane replicado (AKS lo gestiona) | Evita que ocurra | No probado |
| Alargar el *lease* | Lo haría menos frecuente | Descartada: alarga el relevo cuando la primaria muere de verdad |
| Enviar los registros fuera del nodo (Loki, perfil completo) | Lo detecta antes | No en `lite` |
