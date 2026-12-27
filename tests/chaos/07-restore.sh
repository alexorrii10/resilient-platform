#!/usr/bin/env bash
# Destroys the database, volumes included, and restores it from object storage through Git.
# FROM=<archive> restores that archive without destroying first anything it needs.
. "$(dirname "$0")/../../scripts/env.sh"
primary() { kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}'; }
sql() { kubectl -n "$NS" exec -i "$(primary)" -c postgres -- psql -qAtX -d reservations -v ON_ERROR_STOP=1 -c "$1"; }
fingerprint() { sql "SELECT count(*), md5(string_agg(id::text || status, ',' ORDER BY id)) FROM reservations WHERE customer_name <> 'after restore'"; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
rep=${REP:-1}; out=results/raw/07-$rep; mkdir -p "$out"
from=${FROM:-$(kubectl -n "$NS" get cluster db -o jsonpath='{.spec.plugins[0].parameters.serverName}')}
to=db-$(date +%Y%m%d%H%M%S)

before="unknown"
if [ -z "${FROM:-}" ]; then
  # Never destroy something that cannot be brought back.
  [ "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.conditions[?(@.type=="LastBackupSucceeded")].status}{.status.conditions[?(@.type=="ContinuousArchiving")].status}')" = TrueTrue ] || { log "refusing: $from has no finished base backup"; exit 1; }
  log "writing 20 rows just before the disaster"
  sql "INSERT INTO reservations (resource_id, customer_name, starts_at, ends_at) SELECT '00000000-0000-4000-9000-000000000001', 'restore-test', t + n * interval '30 min', t + (n + 1) * interval '30 min' FROM (SELECT date_trunc('hour', now()) + interval '10 years' + floor(random() * 9000) * interval '1 day' AS t) base, generate_series(1, 20) n"
  # SWITCH_WAL=0 measures the loss when the last WAL segment had not been archived yet.
  if [ "${SWITCH_WAL:-1}" = 1 ]; then kubectl -n "$NS" exec "$(primary)" -c postgres -- psql -qAtX -c "SELECT pg_switch_wal()" >/dev/null; sleep 15; fi
  before=$(fingerprint)
fi
log "before: $before; restoring from $from, archiving to $to"

start=$SECONDS
kubectl -n "$NS" delete cluster db --wait=true --timeout=120s >/dev/null
kubectl -n "$NS" delete pvc -l cnpg.io/cluster=db --timeout=60s >/dev/null 2>&1 || true
log "database destroyed; asking for the restore through Git"
git clone -q "$GIT_LOCAL" "$work/p"; cd "$work/p"
cp "$OLDPWD/gitops/platform/database/recovery-local/kustomization.yaml" gitops/platform/database/recovery-local/
sed -i.bak "s/RESTORE_FROM/$from/; s/ARCHIVE_TO/$to/" gitops/platform/database/recovery-local/kustomization.yaml
sed -i.bak 's#database/{env}#database/recovery-{env}#' gitops/bootstrap/root/values.yaml
git commit -qam "Restore the database from $from"; git push -q origin HEAD:main; commit=$(git rev-parse HEAD); cd "$OLDPWD"; refresh
# Nothing is created until Argo CD points to the recovery folder.
until [ "$(kubectl -n argocd get app database -o jsonpath='{.spec.sources[0].path}')" = gitops/platform/database/recovery-local ]; do [ $((SECONDS - start)) -lt 400 ] || { log "root did not change the path"; exit 1; }; sleep 2; done
sync_app database "$commit"
until [ "$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.readyInstances}' 2>/dev/null || true)" -ge 1 ] 2>/dev/null; do [ $((SECONDS - start)) -lt 1800 ] || exit 1; sleep 2; done
[ -n "$(kubectl -n "$NS" get cluster db -o jsonpath='{.spec.bootstrap.recovery}')" ] || { log "the cluster was not created from a backup"; exit 1; }
[ "$(sql "SELECT count(*) FROM pg_tables WHERE tablename = 'reservations'")" = 1 ] || { log "THE RESTORED DATABASE IS EMPTY"; exit 1; }
database=$((SECONDS - start)); log "database restored after $database s"
sync_app reservations "$commit" # migrations newer than the backup
until curl -fsS -m 3 -o /dev/null "$API/availability?business_id=00000000-0000-4000-8000-000000000001&day=2027-03-01" 2>/dev/null; do [ $((SECONDS - start)) -lt 1800 ] || exit 1; sleep 1; done
reads=$((SECONDS - start)); log "reads restored after $reads s"
day=$(printf '20%02d-0%d-1%d' $((RANDOM % 40 + 50)) $((RANDOM % 9 + 1)) $((RANDOM % 10)))
body='{"resource_id":"00000000-0000-4000-9000-000000000002","customer_name":"after restore","starts_at":"'$day'T10:00:00Z","ends_at":"'$day'T10:30:00Z"}'
# A write can be stored and still time out: with one instance, nobody confirms it. Repeating it is safe
# only with the same key.
key=restore-$(date +%s)
post() { curl -s -m 6 -o /dev/null -w '%{http_code}' -X POST "$API/reservations" -H "idempotency-key: $key" -H 'content-type: application/json' -d "$body" || true; }
until code=$(post); [ "$code" = 201 ]; do [ $((SECONDS - start)) -lt 600 ] || { log "writes answer $code"; exit 1; }; sleep 2; done
writes=$((SECONDS - start)); log "writes restored after $writes s"
after=$(fingerprint)
# The new archive has no base copy yet: without one, the next disaster could not be recovered.
backup=$(kubectl -n "$NS" create -o name -f - <<Y
apiVersion: postgresql.cnpg.io/v1
kind: Backup
metadata: { generateName: db-after-restore- }
spec: { cluster: { name: db }, method: plugin, pluginConfiguration: { name: barman-cloud.cloudnative-pg.io } }
Y
)
kubectl -n "$NS" wait --for=jsonpath='{.status.phase}'=completed "$backup" --timeout=300s >/dev/null || log "WARNING: the restored database has no base backup yet"
same=false; [ "$before" = "$after" ] && same=true
printf '{"experiment":7,"repetition":"%s","before":"%s","after":"%s","same_data":%s,"database_s":%s,"reads_s":%s,"writes_s":%s}\n' "$rep" "$before" "$after" "$same" "$database" "$reads" "$writes" | tee "$out/restore.json"
