#!/usr/bin/env bash
# Destroys the database, volumes included, and restores it from object storage through Git.
# Not run through run.sh: there is no service to measure while it lasts.
. "$(dirname "$0")/../../scripts/env.sh"
sql() { kubectl -n "$NS" exec -i "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}')" -c postgres -- psql -qAtX -d reservations -v ON_ERROR_STOP=1 -c "$1"; }
fingerprint() { sql "SELECT count(*), md5(string_agg(id::text || status, ',' ORDER BY id)) FROM reservations"; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
mkdir -p results/raw/07; out=results/raw/07

log "writing 20 rows just before the disaster, to measure what the WAL archive had not saved yet"
sql "INSERT INTO reservations (resource_id, customer_name, starts_at, ends_at) SELECT '00000000-0000-4000-9000-000000000001', 'restore-test', t + n * interval '30 min', t + (n + 1) * interval '30 min' FROM (SELECT date_trunc('hour', now()) + interval '10 years' + floor(random() * 9000) * interval '1 day' AS t) base, generate_series(1, 20) n" >/dev/null
[ "${SWITCH_WAL:-1}" = 1 ] && kubectl -n "$NS" exec "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}')" -c postgres -- psql -qAtX -c "CHECKPOINT" -c "SELECT pg_switch_wal()" >/dev/null && sleep 15
before=$(fingerprint); log "before: $before"

start=$SECONDS
kubectl -n "$NS" delete cluster db --wait=true --timeout=120s >/dev/null
kubectl -n "$NS" delete pvc -l cnpg.io/cluster=db --timeout=60s >/dev/null 2>&1 || true
log "database destroyed; asking for the restore through Git"
git clone -q "$GIT_LOCAL" "$work/platform"
sed -i.bak 's#database/{env}#database/recovery-{env}#' "$work/platform/gitops/bootstrap/root/values.yaml"
git -C "$work/platform" commit -qam "Restore database from backup"; git -C "$work/platform" push -q origin HEAD:main; refresh
until kubectl -n "$NS" get cluster db >/dev/null 2>&1; do [ $((SECONDS - start)) -lt 300 ] || exit 1; sleep 2; done
until [ "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.readyInstances}')" -ge 1 ] 2>/dev/null; do [ $((SECONDS - start)) -lt 1800 ] || exit 1; sleep 2; done
until curl -fsS -m 3 -o /dev/null "$API/availability?business_id=00000000-0000-4000-8000-000000000001&day=2027-03-01"; do sleep 1; done
reads=$((SECONDS - start)); log "reads restored after $reads s"
until [ "$(curl -s -m 6 -o /dev/null -w '%{http_code}' -X POST "$API/reservations" -H 'content-type: application/json' -d "{\"resource_id\":\"00000000-0000-4000-9000-000000000002\",\"customer_name\":\"after\",\"starts_at\":\"2040-01-0$((RANDOM % 9 + 1))T1$((RANDOM % 9)):00:00Z\",\"ends_at\":\"2040-01-10T00:00:00Z\"}" )" != 503 ]; do [ $((SECONDS - start)) -lt 1800 ] || exit 1; sleep 2; done
writes=$((SECONDS - start)); log "writes restored after $writes s"
after=$(sql "SELECT count(*), md5(string_agg(id::text || status, ',' ORDER BY id)) FROM reservations WHERE customer_name <> 'after'")
printf '{"experiment":7,"before":"%s","after":"%s","reads_restored_s":%s,"writes_restored_s":%s}\n' "$before" "$after" "$reads" "$writes" | tee "$out/result.json"
