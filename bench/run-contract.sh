#!/usr/bin/env bash
# Runs the HTTP contract suite (bench:T1, bench:V1, root V1) against one
# build on its root §I port. Extra arguments go to `k6 run`.
#
# usage: bench/run-contract.sh rails|phoenix|go|go-fiber [k6 run args...]
#
# Exit status is k6's: 0 green, 99 a check failed (thresholds crossed).
set -euo pipefail

usage() {
  echo 'usage: bench/run-contract.sh rails|phoenix|go|go-fiber [k6 run args...]' >&2
  exit 2
}

[ "$#" -ge 1 ] || usage
case "$1" in
rails) port=3101 ;;
phoenix) port=3102 ;;
go) port=3103 ;;
go-fiber) port=3104 ;;
*) usage ;;
esac
shift

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
exec k6 run -e "TARGET=http://localhost:$port" "$@" "$here/contract/contract.js"
