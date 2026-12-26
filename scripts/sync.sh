#!/usr/bin/env bash
# Publishes the current commit to the local Git server that Argo CD watches.
. "$(dirname "$0")/env.sh"
for i in $(seq 20); do git push -q --force "$GIT_LOCAL" HEAD:main 2>/dev/null && { refresh; log "pushed $(git rev-parse --short HEAD)"; exit 0; }; sleep 1; done
git push --force "$GIT_LOCAL" HEAD:main
