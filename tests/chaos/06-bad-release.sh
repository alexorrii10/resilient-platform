title="Release a version that fails 20 % of requests"; AFTER=${AFTER:-150}
prepare() { bad_tag=$(scripts/release.sh --bad --build-only); sleep 15; }
inject() {
  scripts/release.sh --use "$bad_tag" >/dev/null
  ( start=$SECONDS
    while [ "$(kubectl -n "$NS" get rollout api -o jsonpath='{.status.abort}')" != true ]; do sleep 2; done
    echo $((SECONDS - start)) >"$out/rolled_back_s" ) & watcher=$!
}
repair() { kill "${watcher:-0}" 2>/dev/null || true; scripts/sync.sh; log "rolled back after $(cat "$out/rolled_back_s" 2>/dev/null || echo '?') s"; }
