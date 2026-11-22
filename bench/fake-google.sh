#!/usr/bin/env bash
# (Re)starts the fake Google (root C5) on 3110 with a given added latency
# (bench:T6, root V13: tests 0 ms, bench runs 50 ms). In dev the fake runs
# under process-compose (`nix` C3, API on BENCH_PC_PORT, default 8090) at
# 0 ms; `start` stops that process, builds the fake and runs the release
# binary itself with FAKE_GOOGLE_LATENCY_MS; `stop` stops the fake this
# script started and hands the port back to process-compose's 0 ms fake,
# when process-compose answers.
#
# usage: bench/fake-google.sh start [latency_ms]   (default 50)
#        bench/fake-google.sh stop
#
# A listener on 3110 that is neither process-compose's nor this script's is
# left alone and `start` fails. Exit 0 on success, 1 on failure, 2 on usage.
set -euo pipefail

usage() {
  echo 'usage: bench/fake-google.sh start [latency_ms] | stop' >&2
  exit 2
}

[ "$#" -ge 1 ] && [ "$#" -le 2 ] || usage
action=$1
latency=${2:-50}
case "$action" in
start) [[ "$latency" =~ ^[0-9]+$ ]] || usage ;;
stop) [ "$#" -eq 1 ] || usage ;;
*) usage ;;
esac

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
tmp=${BENCH_TMP:-$here/tmp}
port=${FAKE_GOOGLE_PORT:-3110}
pc_port=${BENCH_PC_PORT:-8090}
boot_timeout=${BENCH_FAKE_TIMEOUT:-120}
stop_timeout=${BENCH_FAKE_STOP_TIMEOUT:-10}
pidfile=$tmp/fake-google.pid
log=$tmp/fake-google.log
bin=${BENCH_FAKE_BIN:-$root/fixtures/target/release/fake-google}

say() { echo "fake-google: $*" >&2; }

listening() {
  curl -s -o /dev/null --max-time 2 "http://localhost:$port/"
}

# process-compose's API answers on its port (the dev services, nix C3).
pc() {
  process-compose --port "$pc_port" "$@" >/dev/null 2>&1
}

ours() {
  [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null
}

stop_ours() {
  ours || {
    rm -f "$pidfile"
    return 0
  }
  local pid waited=0
  pid=$(cat "$pidfile")
  kill -TERM "$pid"
  while kill -0 "$pid" 2>/dev/null && [ "$waited" -lt "$stop_timeout" ]; do
    sleep 1
    waited=$((waited + 1))
  done
  kill -KILL "$pid" 2>/dev/null || true
  rm -f "$pidfile"
  say "stopped pid $pid"
}

wait_down() {
  local waited=0
  while listening; do
    [ "$waited" -lt "$stop_timeout" ] || return 1
    sleep 1
    waited=$((waited + 1))
  done
}

wait_up() {
  local waited=0
  until listening; do
    [ "$waited" -lt "$boot_timeout" ] || return 1
    sleep 1
    waited=$((waited + 1))
  done
}

measured() {
  curl -s -o /dev/null -w '%{time_total}' "http://localhost:$port/" | awk '{ printf "%d", $1 * 1000 }'
}

mkdir -p "$tmp"
case "$action" in
start)
  stop_ours
  if listening && pc process stop fake-google; then
    say "stopped process-compose's fake-google (port $pc_port)"
  fi
  wait_down || {
    say "port $port still serves and it is not ours; stop that fake first"
    exit 1
  }
  if [ -z "${BENCH_FAKE_BIN:-}" ]; then
    say "cargo build --release"
    cargo build --release --quiet --manifest-path "$root/fixtures/Cargo.toml" >"$log" 2>&1
  fi
  FAKE_GOOGLE_PORT=$port FAKE_GOOGLE_LATENCY_MS=$latency nohup "$bin" >>"$log" 2>&1 &
  echo "$!" >"$pidfile"
  wait_up || {
    say "no answer on $port after ${boot_timeout}s; log $log"
    stop_ours
    exit 1
  }
  say "pid $(cat "$pidfile") on $port, latency $latency ms (measured $(measured) ms)"
  ;;
stop)
  stop_ours
  if pc process start fake-google; then
    wait_up && say "process-compose's fake-google is back on $port (latency 0)"
  else
    say "process-compose does not answer on $pc_port; start the 0 ms fake yourself"
  fi
  ;;
esac
