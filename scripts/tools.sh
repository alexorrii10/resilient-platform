#!/usr/bin/env bash
# Installs pinned CLI versions into .tools/bin and verifies published checksums.
set -euo pipefail
cd "$(dirname "$0")/.."
KIND=v0.33.0 KUBECTL=${KUBECTL_VERSION:-v1.37.0} HELM=v4.3.3 TERRAFORM=1.17.3 K6=v2.4.0 BUILDX=v0.39.1
os=$(uname -s | tr '[:upper:]' '[:lower:]')
case "$(uname -m)" in x86_64) arch=amd64 ;; arm64|aarch64) arch=arm64 ;; *) echo "unsupported arch" >&2; exit 1 ;; esac
k6os=$os; k6ext=tar.gz; [ "$os" = darwin ] && { k6os=macos; k6ext=zip; }
bin="$PWD/.tools/bin"; mkdir -p "$bin"
tmp=$(mktemp -d); trap 'rm -rf "$tmp"' EXIT
sha() { shasum -a 256 "$1" | cut -d' ' -f1; }
# fetch <name> <url> <checksum-url>
fetch() {
  local f="$tmp/$1" base; base=$(basename "$2")
  curl -fsSL --retry 3 -o "$f" "$2"
  curl -fsSL --retry 3 -o "$f.sums" "$3"
  local want; want=$(awk -v b="$base" 'NF==1{print $1; exit} {n=$2; sub(/^\*/,"",n); sub(/^.*\//,"",n); if(n==b){print $1; exit}}' "$f.sums")
  [ -n "$want" ] && [ "$(sha "$f")" = "$want" ] || { echo "checksum mismatch: $1" >&2; return 1; }
}
kind() { fetch kind "https://github.com/kubernetes-sigs/kind/releases/download/$KIND/kind-$os-$arch" "https://github.com/kubernetes-sigs/kind/releases/download/$KIND/kind-$os-$arch.sha256sum"; install -m755 "$tmp/kind" "$bin/kind"; }
kubectl() { local u="https://dl.k8s.io/release/$KUBECTL/bin/$os/$arch/kubectl"; fetch kubectl "$u" "$u.sha256"; install -m755 "$tmp/kubectl" "$bin/kubectl"; }
helm() { local u="https://get.helm.sh/helm-$HELM-$os-$arch.tar.gz"; fetch helm "$u" "$u.sha256sum"; tar -xzf "$tmp/helm" -C "$tmp" "$os-$arch/helm"; install -m755 "$tmp/$os-$arch/helm" "$bin/helm"; }
terraform() { local u="https://releases.hashicorp.com/terraform/$TERRAFORM"; fetch tf "$u/terraform_${TERRAFORM}_${os}_${arch}.zip" "$u/terraform_${TERRAFORM}_SHA256SUMS"; unzip -qo "$tmp/tf" terraform -d "$tmp/tfx"; install -m755 "$tmp/tfx/terraform" "$bin/terraform"; }
k6() { local u="https://github.com/grafana/k6/releases/download/$K6"; fetch k6 "$u/k6-$K6-$k6os-$arch.$k6ext" "$u/k6-$K6-checksums.txt"; mkdir -p "$tmp/k6x"; if [ $k6ext = zip ]; then unzip -qo "$tmp/k6" -d "$tmp/k6x"; else tar -xzf "$tmp/k6" -C "$tmp/k6x"; fi; install -m755 "$(find "$tmp/k6x" -name k6 -type f)" "$bin/k6"; }
# checksums.txt omits the macOS builds, so those are pinned to the digest GitHub reports for each asset.
buildx() {
  local f="buildx-$BUILDX.$os-$arch" u="https://github.com/docker/buildx/releases/download/$BUILDX" want
  case "$os-$arch" in
    darwin-amd64) want=52f6c18ba57d1d103aaaecd9c38087af124909c83aa8aa66fd6f130fc6c0619d ;;
    darwin-arm64) want=7a7f10602f0826d36b046e8db012b4cbfaa4ba56f9d2a5d374fe5bb7ae864fc4 ;;
    *) want=$(curl -fsSL "$u/checksums.txt" | awk -v b="*$f" '$2==b{print $1}') ;;
  esac
  curl -fsSL --retry 3 -o "$tmp/buildx" "$u/$f"
  [ -n "$want" ] && [ "$(sha "$tmp/buildx")" = "$want" ] || { echo "checksum mismatch: buildx" >&2; return 1; }
  install -m755 "$tmp/buildx" "$bin/docker-buildx"
}
pids=(); names=("$@"); [ $# -gt 0 ] || names=(kind kubectl helm terraform k6 buildx)
for t in "${names[@]}"; do ( "$t" ) & pids+=($!); done
rc=0; for i in "${!pids[@]}"; do wait "${pids[$i]}" && echo "ok ${names[$i]}" || { echo "FAILED ${names[$i]}" >&2; rc=1; }; done
exit $rc
