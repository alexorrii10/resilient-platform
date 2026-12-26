# ApiErrorBudgetBurn: la API devuelve demasiados 5xx

**Qué significa:** al ritmo actual, el margen de error del mes se agota en unos dos días.

1. **¿Hay una versión nueva desplegándose?** `kubectl -n reservations get rollout api`
   Si está a medias, retírala: `kubectl -n reservations patch rollout api --subresource status --type merge -p '{"status":{"abort":true}}'`. Después revierte el commit en Git.
2. **¿Es 500 o 503?** Panel "Requests per second by status".
   - `503`: la API funciona y la base de datos no contesta. Sigue en [database.md](database.md).
   - `500`: es un fallo del código. Busca `unhandled error` en los logs y copia el `request_id`.
3. **¿Es un solo Pod?** `sum by (pod) (rate(http_requests_total{status=~"5.."}[5m]))`. Si lo es, bórralo y mira su nodo.

**No hagas:** reiniciar toda la API "por si acaso". Pierdes las pistas y vacías las conexiones a la vez.
