#!/usr/bin/env bash
# Stops the build bench/run.sh started (bench:T2, bench:C3): TERM to the
# process group of the pid it recorded (bench/run.sh starts the server as
# its group's leader), then KILL to the group if any member is still up
# after BENCH_STOP_TIMEOUT seconds (default 30). The whole group, not the
# pid alone: Puma's workers and Solid Queue's processes outlived their
# master and loaded the next build (bench B10). A pid that leads no group
# (a server started before that) is signalled alone. A server this script
# did not start is left alone.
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

# The group when the pid leads one, else the pid.
target=$pid
[ "$(ps -o pgid= -p "$pid" | tr -d ' ')" != "$pid" ] || target=-$pid

kill -TERM -- "$target" 2>/dev/null || true
waited=0
while kill -0 -- "$target" 2>/dev/null; do
  if [ "$waited" -ge "$timeout" ]; then
    echo "stop: $build: pid $pid or its group still up after ${timeout}s; KILL" >&2
    kill -KILL -- "$target" 2>/dev/null || true
    break
  fi
  sleep 1
  waited=$((waited + 1))
done
rm -f "$pidfile"
echo "stop: $build: stopped pid $pid" >&2
