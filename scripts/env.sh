# Sourced by the other scripts. Everything stays inside this folder: your ~/.kube is not touched.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
[ -f .env ] && { set -a; . ./.env; set +a; }  # optional, e.g. DOCKER_CONTEXT=colima-portfolio
export PATH="$PWD/.tools/bin:$PATH" KUBECONFIG="$PWD/kubeconfig"
export HELM_CONFIG_HOME="$PWD/.tools/helm" HELM_CACHE_HOME="$PWD/.tools/helm" HELM_DATA_HOME="$PWD/.tools/helm"
CLUSTER=resilient
GIT_LOCAL=git://127.0.0.1:9418/platform.git
GIT_CLUSTER=git://git-server.git-server.svc.cluster.local/platform.git
API=http://127.0.0.1:8080
NS=reservations
PROFILE=${PROFILE:-full}
EXTRA=${EXTRA:-[]}
log() { printf '\033[1m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }
root_app() { sed -e "s#REPO_URL#$GIT_CLUSTER#" -e "s#PROFILE#$PROFILE#" -e "s#EXTRA#$EXTRA#" gitops/bootstrap/root-app.yaml | kubectl apply -f -; }
refresh() { kubectl -n argocd annotate applications --all argocd.argoproj.io/refresh=normal --overwrite >/dev/null 2>&1 || true; }
# Asks Argo CD to apply one application now: sync_app <name> [commit]
sync_app() {
  kubectl -n argocd patch application "$1" --type merge -p "{\"operation\":{\"initiatedBy\":{\"username\":\"make\"},\"retry\":{\"limit\":10},\"sync\":{\"revision\":\"${2:-main}\",\"revisions\":[\"${2:-main}\"],\"sourcePositions\":[1],\"syncOptions\":[\"CreateNamespace=true\",\"ServerSideApply=true\",\"SkipDryRunOnMissingResource=true\"]}}}" >/dev/null
}
