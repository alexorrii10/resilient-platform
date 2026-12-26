#!/usr/bin/env bash
# Waits until every application is synced and healthy and the API answers.
. "$(dirname "$0")/env.sh"
deadline=$((SECONDS + ${TIMEOUT:-$([ "$PROFILE" = lite ] && echo 3600 || echo 900)})); last=""
# The database is never synced automatically (docs/decisiones/0004). This creates it the first time and
# leaves a mark, so that it can never be created empty again after being lost.
create_database_once() {
  kubectl -n argocd get configmap database-created >/dev/null 2>&1 && return
  kubectl -n argocd get application database >/dev/null 2>&1 || return 0
  sync_app database && kubectl -n argocd create configmap database-created --from-literal=at="$(date -u +%FT%TZ)" >/dev/null && log "database created for the first time"
}
while :; do
  create_database_once
  state=$(kubectl -n argocd get applications -o jsonpath='{range .items[*]}{.metadata.name}{"="}{.status.sync.status}{"/"}{.status.health.status}{"\n"}{end}' 2>/dev/null || true)
  pending=$(grep -v '=Synced/Healthy$' <<<"$state" | tr '\n' ' ' || true)
  [ "$pending" != "$last" ] && { log "pending: ${pending:-none}"; last=$pending; }
  if [ -n "$state" ] && [ -z "$pending" ] && curl -fsS -m 3 -o /dev/null "$API/availability?business_id=00000000-0000-4000-8000-000000000001&day=2027-03-01"; then
    log "ready: API $API, Grafana http://127.0.0.1:3000, Prometheus http://127.0.0.1:9090"; exit 0
  fi
  [ $SECONDS -lt $deadline ] || { log "timeout"; exit 1; }
  sleep 5
done
