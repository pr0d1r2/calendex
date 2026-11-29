#!/usr/bin/env bash
# Effort recorder (root C11, scripts:T3): appends one row per worker per wave
# to bench/effort.md, in the table's own column order.
#
# usage: scripts/effort.sh BUILD WAVE NODE CALLS REFUSALS DEFECTS WALL [NOTES]
#
#   BUILD     rails | phoenix | go | go-fiber | all | -
#   WAVE      e.g. wave-28, scaffold, backprop
#   NODE      the node worked on, e.g. `booking (T5)`
#   CALLS     the worker's tool calls; REFUSALS commits the gate refused;
#   DEFECTS   bugs found after the gate went green (whole numbers)
#   WALL      wall time, e.g. `25 min`
#   NOTES     free text, `-` when empty
#
# EFFORT_FILE names another table (bats); EFFORT_DATE another date. A `|`
# in a field is escaped, so it cannot split the row. Exit 0 on success, 2
# on usage.
set -euo pipefail

usage() {
  echo 'usage: scripts/effort.sh BUILD WAVE NODE CALLS REFUSALS DEFECTS WALL [NOTES]' >&2
  exit 2
}

[ "$#" -ge 7 ] && [ "$#" -le 8 ] || usage
case "$1" in rails | phoenix | go | go-fiber | all | -) ;; *) usage ;; esac
for n in "$4" "$5" "$6"; do [[ "$n" =~ ^[0-9]+$ ]] || usage; done
[ -n "$2" ] && [ -n "$3" ] && [ -n "$7" ] || usage

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
file=${EFFORT_FILE:-$root/bench/effort.md}
day=${EFFORT_DATE:-$(date +%Y-%m-%d)}
[ -f "$file" ] || {
  echo "effort: no table at $file" >&2
  exit 2
}

cell() { local v=${1//|/\\|}; echo "${v:--}"; }

printf '| %s | %s | %s | %s | %s | %s | %s | %s | %s |\n' "$day" "$(cell "$2")" "$1" "$(cell "$3")" \
  "$4" "$5" "$6" "$(cell "$7")" "$(cell "${8:-}")" >>"$file"
