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
log() { printf '\033[1m[%s] %s\033[0m\n' "$(date +%H:%M:%S)" "$*" >&2; }
