# ApiReadLatencyHigh: las lecturas van lentas

**Qué significa:** el p95 de las lecturas supera los 300 ms desde hace 5 minutos.

1. **¿Se espera por una conexión?** Panel "requests waiting for a connection". Si es mayor que 0, el límite es la base de datos o el tamaño del grupo de conexiones.
2. **¿CPU al límite?** Panel "CPU per API Pod". Si está cerca de 1, añade copias.
3. **¿Una consulta lenta?** PostgreSQL registra las que superan 500 ms: `kubectl -n reservations logs db-1 -c postgres | grep duration`
4. **¿Ha crecido el tráfico?** Compáralo con el de ayer a la misma hora.

**Cuidado:** aumentar `DB_POOL_SIZE` sin mirar puede empeorarlo. Copias x tamaño debe quedar por debajo de `max_connections` (150), contando también las del canary.
