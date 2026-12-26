#!/usr/bin/env bash
# Runs one experiment under load and measures it from the client's side.
# usage: tests/chaos/run.sh <n> [repetition]     RATE, WARMUP and AFTER can be changed.
. "$(dirname "$0")/../../scripts/env.sh"
n=$1 rep=${2:-1} RATE=${RATE:-20} WARMUP=${WARMUP:-20}
file=$(ls tests/chaos/"$(printf %02d "$n")"-*.sh); . "$file"   # defines title, AFTER, inject, repair
AFTER=${AFTER_OVERRIDE:-${AFTER:-60}}
out=results/raw/$(printf %02d "$n")-$rep; rm -rf "$out"; mkdir -p "$out"; export RUN_ID="e$n-$rep-$(date +%s)"
log "experiment $n, repetition $rep: $title"
if declare -F prepare >/dev/null; then prepare; fi
k6 run -q --no-usage-report -e API="$API" -e RATE="$RATE" -e DURATION="$((WARMUP + AFTER))s" -e RUN_ID="$RUN_ID" -e NO_THRESHOLDS=1 \
  --out csv="$out/samples.csv" --console-output "$out/confirmed.log" --summary-export "$out/summary.json" tests/load/reservations.js >"$out/k6.txt" 2>&1 & k6=$!
trap 'kill $k6 2>/dev/null || true; repair >/dev/null 2>&1 || true' EXIT
sleep "$WARMUP"
date +%s >"$out/injected_at"; log "injecting failure"
inject
wait $k6 || true
log "repairing"; repair; trap - EXIT
tests/chaos/verify.sh "$out" | tee "$out/verify.txt"
.venv/bin/python tests/chaos/report.py "$out" "$n" "$rep" "$RATE" "$title" | tee "$out/result.json"
