#!/usr/bin/env bash
# Runs several experiments in a row: tests/chaos/batch.sh 1:1 1:2 3:1   (experiment:repetition)
# Never in parallel: they share the cluster and would contaminate each other's measurements.
. "$(dirname "$0")/../../scripts/env.sh"
for item in "$@"; do
  tests/chaos/run.sh "${item%:*}" "${item#*:}" 2>&1 | grep -E '^\{|restored|rolled|rror' || echo "experiment $item FAILED"
  sleep "${PAUSE:-15}"
done
