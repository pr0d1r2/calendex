#!/usr/bin/env bash
# Stops the build bench/run.sh started (bench:T2, bench:C3): TERM to the
# pid it recorded, then KILL if the server has not exited after
# BENCH_STOP_TIMEOUT seconds (default 30). Only that pid is signalled;
# a server this script did not start is left alone.
#
# usage: bench/stop.sh rails|phoenix|go|go-fiber
#
# Exit 0 when the server is stopped or was not running, 2 on usage.
set -euo pipefail

usage() {
  echo 'usage: bench/stop.sh rails|phoenix|go|go-fiber' >&2
  exit 2
}

[ "$#" -eq 1 ] || usage
build=$1
case "$build" in rails | phoenix | go | go-fiber) ;; *) usage ;; esac

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
tmp=${BENCH_TMP:-$here/tmp}
timeout=${BENCH_STOP_TIMEOUT:-30}
pidfile=$tmp/$build.pid

if [ ! -f "$pidfile" ]; then
  echo "stop: $build: not running (no $pidfile)" >&2
  exit 0
fi
pid=$(cat "$pidfile")
if ! kill -0 "$pid" 2>/dev/null; then
  echo "stop: $build: pid $pid already gone" >&2
  rm -f "$pidfile"
  exit 0
fi

kill -TERM "$pid"
waited=0
while kill -0 "$pid" 2>/dev/null; do
  if [ "$waited" -ge "$timeout" ]; then
    echo "stop: $build: pid $pid still up after ${timeout}s; KILL" >&2
    kill -KILL "$pid" 2>/dev/null || true
    break
  fi
  sleep 1
  waited=$((waited + 1))
done
rm -f "$pidfile"
echo "stop: $build: stopped pid $pid" >&2
