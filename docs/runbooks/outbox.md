# OutboxStuck: los avisos no salen

**Qué significa:** las reservas funcionan, pero los avisos se acumulan. No se pierde ninguno: siguen en la tabla `outbox`.

1. `kubectl -n reservations get pods -l app.kubernetes.io/name=notifier`
2. `kubectl -n reservations logs deploy/notifier --tail=50`. Busca `database error`.
3. Si el Pod está sano y la cola crece, no da abasto: sube las copias. `SKIP LOCKED` evita que dos envíen el mismo aviso.

**Al recuperarse** saldrán todos seguidos. Con un proveedor real, revisa antes si tiene sentido enviar avisos antiguos.
