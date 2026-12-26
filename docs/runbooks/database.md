# DatabaseDegraded: faltan instancias de PostgreSQL

**Qué significa:** con 2 de 3 se sigue escribiendo. Con 1 de 3 **solo se lee**, porque ninguna réplica puede confirmar.

1. `kubectl -n reservations get cluster db` muestra el estado y cuál es la primaria.
2. **¿Relevo en curso?** Debe acabar en menos de 60 s. No borres Pods mientras tanto.
3. **¿Un Pod `Pending`?** Casi siempre es su nodo: el disco es local y no puede arrancar en otro sitio.
4. **¿Disco lleno?** Si falla el archivado, el WAL se acumula. Mira la condición `ContinuousArchiving`:
   `kubectl -n reservations get cluster db -o jsonpath='{.status.conditions}'`

**Si se ha perdido todo:** restaura desde la copia con el procedimiento de `tests/chaos/07-restore.sh`. **No dejes que nada cree un clúster nuevo:** nacería vacío (decisión 0004).
