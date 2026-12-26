#!/usr/bin/env bash
# Runs several experiments in a row: tests/chaos/batch.sh 1:1 1:2 3:1   (experiment:repetition)
# Never in parallel: they share the cluster and would contaminate each other's measurements.
. "$(dirname "$0")/../../scripts/env.sh"
# On small computers Argo CD is paused, to leave memory to what is being measured. It takes no part in
# these failures, except in 6 and 7, which need it.
argo() { [ "$PROFILE" = lite ] || return 0; kubectl -n argocd scale statefulset/argocd-application-controller deploy/argocd-repo-server --replicas="$1" >/dev/null; }
trap 'argo 1' EXIT
for item in "$@"; do
  case ${item%:*} in 6) argo 1; sleep 45 ;; *) argo 0 ;; esac
  tests/chaos/run.sh "${item%:*}" "${item#*:}" 2>&1 | grep -E '^\{|restored|rolled|rror' || echo "experiment $item FAILED"
  sleep "${PAUSE:-15}"
done
