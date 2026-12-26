#!/usr/bin/env bash
# Compares the ids the API confirmed with 201 against the rows in PostgreSQL.
. "$(dirname "$0")/../../scripts/env.sh"
out=$1
grep -oE 'CONFIRMED [0-9a-f-]{36}' "$out/confirmed.log" | awk '{print $2}' | sort -u >"$out/confirmed.ids" || true
for i in $(seq 60); do
  primary=$(kubectl -n "$NS" get cluster db -o jsonpath='{.status.currentPrimary}' 2>/dev/null || true)
  if [ -n "$primary" ] && kubectl -n "$NS" exec -i "$primary" -c postgres -- psql -qAtX -d reservations -v ON_ERROR_STOP=1 \
    -c "SELECT id FROM reservations WHERE customer_name = 'load $RUN_ID'" >"$out/stored.raw" 2>/dev/null; then break; fi
  sleep 2
done
sort -u "$out/stored.raw" >"$out/stored.ids"
echo "confirmed=$(wc -l <"$out/confirmed.ids" | tr -d ' ') stored=$(wc -l <"$out/stored.ids" | tr -d ' ') lost=$(comm -23 "$out/confirmed.ids" "$out/stored.ids" | wc -l | tr -d ' ') unconfirmed=$(comm -13 "$out/confirmed.ids" "$out/stored.ids" | wc -l | tr -d ' ')"
