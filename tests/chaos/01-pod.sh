title="Delete one API Pod"; AFTER=${AFTER:-40}
inject() { kubectl -n "$NS" delete "$(kubectl -n "$NS" get pods -l app.kubernetes.io/name=api -o name | head -1)" --wait=false; }
repair() { kubectl -n "$NS" wait --for=condition=Ready pod -l app.kubernetes.io/name=api --timeout=120s >/dev/null; }
