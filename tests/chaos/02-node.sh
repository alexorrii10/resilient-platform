title="Stop a node that runs the API (and not the primary database)"; AFTER=${AFTER:-150}
inject() {
  local primary_node; primary_node=$(kubectl -n "$NS" get pod "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}')" -o jsonpath='{.spec.nodeName}')
  node=$(kubectl -n "$NS" get pods -l app.kubernetes.io/name=api -o jsonpath='{range .items[*]}{.spec.nodeName}{"\n"}{end}' | grep -vx "$primary_node" | grep -v control-plane | head -1)
  local start=$SECONDS; docker stop -t 1 "$node" >/dev/null; log "stopped $node"
  # Capacity is back when 3 ready Pods run outside the stopped node.
  ( while :; do
      ready=$(kubectl -n "$NS" get pods -l app.kubernetes.io/name=api -o jsonpath='{range .items[*]}{.spec.nodeName}{" "}{.status.conditions[?(@.type=="Ready")].status}{"\n"}{end}' | grep -v "^$node " | grep -c True || true)
      [ "$ready" -ge 3 ] && { echo $((SECONDS - start)) >"$out/capacity_restored_s"; break; }; sleep 2
    done ) & watcher=$!
}
repair() { kill "${watcher:-0}" 2>/dev/null || true; docker start "$node" >/dev/null; kubectl wait --for=condition=Ready "node/$node" --timeout=180s >/dev/null; kubectl -n "$NS" wait --for=condition=Ready cluster/db --timeout=300s >/dev/null; log "capacity restored after $(cat "$out/capacity_restored_s" 2>/dev/null || echo '?') s"; }
