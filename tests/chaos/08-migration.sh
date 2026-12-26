title="Schema change with two versions running (expand and contract)"; AFTER=${AFTER:-30}
# Expand step only: adds a nullable column and an index without blocking writes, while the current
# version keeps running. The dangerous form (rename, NOT NULL) is explained in docs/decisiones/0005.
primary() { kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}'; }
sql() { kubectl -n "$NS" exec -i "$(primary)" -c postgres -- psql -qX -d reservations -v ON_ERROR_STOP=1 -c "$1"; }
inject() {
  sql "SET lock_timeout='1s'; ALTER TABLE reservations ADD COLUMN IF NOT EXISTS notes text"
  sql "CREATE INDEX CONCURRENTLY IF NOT EXISTS reservations_customer_idx ON reservations (customer_name)"
}
repair() { sql "DROP INDEX CONCURRENTLY IF EXISTS reservations_customer_idx"; sql "ALTER TABLE reservations DROP COLUMN IF EXISTS notes"; }
