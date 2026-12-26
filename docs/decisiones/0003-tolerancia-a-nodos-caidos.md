# 0003: mover los Pods de un nodo caído a los 30 segundos

- **Fecha:** 2026-12-26
- **Estado:** aceptada

## Problema

Por defecto, Kubernetes espera 300 segundos antes de expulsar los Pods de un nodo que no responde. El objetivo es recuperar la capacidad en menos de 5 minutos.

## Opciones

| Opción | A favor | En contra |
|---|---|---|
| 300 s (por defecto) | Aguanta cortes de red cortos sin mover nada | Incumple el objetivo por sí solo |
| 30 s | Recupera pronto | Un corte de medio minuto provoca movimientos innecesarios |
| 0 s | Lo más rápido | Cualquier parpadeo mueve Pods y puede saturar el resto |

## Decisión

`tolerationSeconds: 30` en la API, el notifier, Envoy y PostgreSQL. La API no guarda estado, así que moverla de más sale barato.

El tiempo real es mayor: antes Kubernetes tarda unos 50 s en dar el nodo por perdido.

## Consecuencias

- En PostgreSQL, el Pod expulsado no puede arrancar en otro nodo: su disco es local y la antiafinidad es obligatoria. Quedan 2 de 3 instancias hasta que vuelve el nodo, y sigue habiendo escrituras.
- `nodeTaintsPolicy: Honor` es necesario: sin él, el nodo caído cuenta en el reparto y el Pod nuevo se queda en `Pending`.
