#!/usr/bin/env bash
# Local release: builds an image and changes the version in Git. Argo CD and Argo Rollouts do the rest.
# --bad builds a version that fails 20 % of the time. Your repository is not modified: the change is
# committed to a temporary clone of the local Git server.
. "$(dirname "$0")/env.sh"
bad=0; [ "${1:-}" = --bad ] && bad=0.2
tag="$(git rev-parse --short HEAD)-$(date +%H%M%S)$([ "$bad" = 0 ] || echo -bad)"
docker-buildx build -q --load --provenance=false --build-arg APP_VERSION="$tag" --build-arg FAULT_ERROR_RATE="$bad" --target api -t "reservations-api:$tag" app >/dev/null
kind load docker-image --name "$CLUSTER" "reservations-api:$tag" >/dev/null 2>&1
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
git clone -q "$GIT_LOCAL" "$work/p"
sed -i.bak -E "s/(name: reservations-api, newTag: )[^ }]+/\1$tag/" "$work/p/gitops/apps/reservations/local/kustomization.yaml"
rm "$work/p/gitops/apps/reservations/local/kustomization.yaml.bak"
git -C "$work/p" commit -qam "Release $tag"; git -C "$work/p" push -q origin HEAD:main
refresh; log "released $tag"; echo "$tag"
