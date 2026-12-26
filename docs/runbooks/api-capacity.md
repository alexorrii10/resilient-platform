# ApiCapacityLow: quedan menos de 2 copias listas

1. `kubectl get nodes`. Si hay un nodo `NotReady`, los Pods se mueven solos en unos 90 s. Espera y vigila.
2. `kubectl -n reservations get pods -l app.kubernetes.io/name=api -o wide`
   - `Pending`: falta sitio o lo impide el reparto. Lee los eventos con `describe`.
   - `CrashLoopBackOff`: `kubectl logs --previous`.
   - `Running` pero no listo: no llega a la base de datos. Sigue en [database.md](database.md).
