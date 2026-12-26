#!/usr/bin/env bash
# Local release: builds an image and changes the version in Git. Argo CD and Argo Rollouts do the rest.
# --bad builds a version that fails 20 % of the time. Your repository is not modified: the change is
# committed to a temporary clone of the local Git server.
. "$(dirname "$0")/env.sh"
# --build-only prepares the image and prints its tag; --use <tag> releases one already prepared.
bad=0 mode=all tag=""
while [ $# -gt 0 ]; do
  case $1 in --bad) bad=0.2 ;; --build-only) mode=build ;; --use) mode=use tag=$2; shift ;; esac; shift
done
if [ "$mode" != use ]; then
  tag="$(git rev-parse --short HEAD)-$(date +%H%M%S)$([ "$bad" = 0 ] || echo -bad)"
  docker-buildx build -q --load --provenance=false --build-arg APP_VERSION="$tag" --build-arg FAULT_ERROR_RATE="$bad" --target api -t "reservations-api:$tag" app >/dev/null
  kind load docker-image --name "$CLUSTER" "reservations-api:$tag" >/dev/null 2>&1
fi
if [ "$mode" != build ]; then
  work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
  git clone -q "$GIT_LOCAL" "$work/p"
  perl -pi -e "s/(name: reservations-api, newTag: )[^ }]+/\${1}$tag/" "$work/p/gitops/apps/reservations/local/kustomization.yaml"
  git -C "$work/p" commit -qam "Release $tag"; git -C "$work/p" push -q origin HEAD:main
  refresh; log "released $tag"
fi
echo "$tag"
