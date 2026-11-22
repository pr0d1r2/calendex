#!/usr/bin/env bash
# Runs the 50-way booking race (bench:T3, bench:V2, root V2) against one
# build on its root §I port, `runs` times (default 5). After each run it
# cancels the winning booking through its `/b/:token` cancel, so the next
# run finds the slot free again.
#
# usage: bench/run-race.sh rails|phoenix|go|go-fiber [runs]
#
# Prints each run's `race 303=.. 409=.. other=..` line and a count of each
# `unexpected=<status>`. Exit status: 0 when every run was 1 x 303 and
# 49 x 409, 1 when any run was not or a cancel failed, 2 for usage.
set -euo pipefail

usage() {
  echo 'usage: bench/run-race.sh rails|phoenix|go|go-fiber [runs]' >&2
  exit 2
}

[ "$#" -ge 1 ] && [ "$#" -le 2 ] || usage
case "$1" in
rails) port=3101 ;;
phoenix) port=3102 ;;
go) port=3103 ;;
go-fiber) port=3104 ;;
*) usage ;;
esac
runs=${2:-5}
[[ "$runs" =~ ^[1-9][0-9]*$ ]] || usage

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
target="http://localhost:$port"
log=$(mktemp)
trap 'rm -f "$log"' EXIT

failed=0
for run in $(seq 1 "$runs"); do
  status=0
  # RACE_OUT=<stem> (bench/bench.sh) keeps each run's k6 JSON summary as
  # <stem>-<run>.json and its row as <stem>-<run>.row.json (bench:T4).
  out=()
  [ -z "${RACE_OUT:-}" ] || out=(--summary-export "$RACE_OUT-$run.json" -e "ROW_JSON=$RACE_OUT-$run.row.json")
  k6 run --quiet ${out[@]+"${out[@]}"} -e "TARGET=$target" "$here/race.js" >"$log" 2>&1 || status=$?
  echo "run $run: $(grep -m1 '^race ' "$log" || echo 'race no summary')"
  grep -o 'unexpected=[0-9]*' "$log" | sort | uniq -c | sed 's/^/  /' || true
  [ "$status" -eq 0 ] || failed=1
  winner=$(grep -o 'winner=/b/[^" ]*' "$log" | sed 's/^winner=//' || true)
  for path in $winner; do
    k6 run --quiet -e "TARGET=$target" -e "CANCEL=$path" "$here/race.js" >"$log" 2>&1 || {
      echo "  cancel of $path failed" >&2
      failed=1
    }
  done
done
exit "$failed"
