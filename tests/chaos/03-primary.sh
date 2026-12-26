title="Delete the primary PostgreSQL instance"; AFTER=${AFTER:-90}
inject() { kubectl -n "$NS" delete pod "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}')" --grace-period=0 --force --wait=false 2>/dev/null; }
repair() { sleep 5; kubectl -n "$NS" wait --for=condition=Ready cluster/db --timeout=300s >/dev/null; }
