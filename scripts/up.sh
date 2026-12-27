#!/usr/bin/env bash
# Creates the whole local environment from scratch. Can be run again safely.
. "$(dirname "$0")/env.sh"
[ -x .tools/bin/kind ] || scripts/tools.sh
[ -z "$(git status --porcelain)" ] || log "warning: only committed changes are deployed"

if ! kind get clusters 2>/dev/null | grep -qx "$CLUSTER"; then
  log "creating cluster"
  config=infra/local/kind.yaml; [ "$PROFILE" = lite ] && config=infra/local/kind-lite.yaml
  kind create cluster --config "${KIND_CONFIG:-$config}" --wait 120s
fi
# The default (128) is too low for this many controllers: kube-proxy dies with "too many open files".
# It goes back to 128 when Docker restarts: run `make up` again after restarting the computer.
docker exec "$CLUSTER-control-plane" sysctl -qw fs.inotify.max_user_instances=1024

tag=$(sed -nE 's/.*name: reservations-api, newTag: "?([^" }]+).*/\1/p' gitops/apps/reservations/local/kustomization.yaml)
log "building images $tag"
pids=()
for t in api notifier migrations; do
  docker-buildx build -q --load --provenance=false --build-arg APP_VERSION="$tag" --target "$t" -t "reservations-$t:$tag" app & pids+=($!)
done
docker-buildx build -q --load --provenance=false -t git-server:1.1.0 infra/local/git-server & pids+=($!)
for p in "${pids[@]}"; do wait "$p"; done
kind load docker-image --name "$CLUSTER" git-server:1.1.0 "reservations-api:$tag" "reservations-notifier:$tag" "reservations-migrations:$tag"

log "namespaces and generated credentials"
for ns in argocd git-server object-storage monitoring "$NS"; do
  kubectl get ns "$ns" >/dev/null 2>&1 || kubectl create ns "$ns"
done
kubectl label ns "$NS" gateway-access=true --overwrite >/dev/null
if ! kubectl -n object-storage get secret s3-config >/dev/null 2>&1; then
  key=$(openssl rand -hex 10) secret=$(openssl rand -hex 24)
  printf '{"identities":[{"name":"backups","credentials":[{"accessKey":"%s","secretKey":"%s"}],"actions":["Admin","Read","Write","List","Tagging"]}]}' "$key" "$secret" |
    kubectl -n object-storage create secret generic s3-config --from-file=s3.json=/dev/stdin
  printf 'ACCESS_KEY_ID=%s\nSECRET_ACCESS_KEY=%s\n' "$key" "$secret" |
    kubectl -n "$NS" create secret generic s3-credentials --from-env-file=/dev/stdin
fi
kubectl -n "$NS" get secret db-api >/dev/null 2>&1 || {
  printf 'username=api\npassword=%s\n' "$(openssl rand -hex 24)" | kubectl -n "$NS" create secret generic db-api --type=kubernetes.io/basic-auth --from-env-file=/dev/stdin
  kubectl -n "$NS" label secret db-api cnpg.io/reload=true
}
kubectl -n monitoring get secret grafana-admin >/dev/null 2>&1 ||
  printf 'user=admin\npassword=%s\n' "$(openssl rand -hex 12)" | kubectl -n monitoring create secret generic grafana-admin --from-env-file=/dev/stdin

log "local Git server"
kubectl apply -f infra/local/git-server/server.yaml
kubectl -n git-server rollout status deploy/git-server --timeout=120s
scripts/sync.sh

log "Argo CD and root application"
helm upgrade --install argocd argo-cd --repo https://argoproj.github.io/argo-helm --version 10.20.14 \
  -n argocd -f gitops/bootstrap/argocd-values.yaml --set server.replicas="$([ "$PROFILE" = lite ] && echo 0 || echo 1)" --wait --timeout 5m >/dev/null
root_app

[ "${1:-}" = --no-wait ] || scripts/wait.sh
