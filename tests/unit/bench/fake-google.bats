#!/usr/bin/env bats
# Mirror of bench/fake-google.sh (bench:T6, root V13, paradigm/V30). curl,
# process-compose and cargo are stubs; the "fake" is a stub binary
# (BENCH_FAKE_BIN) that marks the port as serving while it runs, so the
# real port 3110 and the dev services are never touched.

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/fake-google.sh"
  export BENCH_TMP="$BATS_TEST_TMPDIR/tmp"
  export CALLS="$BATS_TEST_TMPDIR/calls" UP="$BATS_TEST_TMPDIR/up"
  export BENCH_FAKE_TIMEOUT=5 BENCH_FAKE_STOP_TIMEOUT=1
  bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  : >"$CALLS"
  stub curl '[ -f "$UP" ] || exit 7; case "$*" in *time_total*) printf 0.051 ;; esac'
  # process-compose: with PC_UP it stops (port free) and starts (port
  # serves) its fake-google; without, its API does not answer.
  stub process-compose 'log; [ -n "${PC_UP:-}" ] || exit 1; case "$*" in *"process stop"*) rm -f "$UP" ;; *"process start"*) touch "$UP" ;; esac'
  stub cargo 'log'
  stub fake 'log "latency=$FAKE_GOOGLE_LATENCY_MS port=$FAKE_GOOGLE_PORT"; touch "$UP"; trap "rm -f \"\$UP\"; exit 0" TERM; while :; do sleep 0.1; done'
  export BENCH_FAKE_BIN="$bin/fake"
  PATH="$bin:$PATH"
}

stub() {
  # log with no argument logs the stub's own call.
  printf '#!/usr/bin/env bash\nargs="$*"\nlog() { echo "$(basename "$0") ${*:-$args}" >>"$CALLS"; }\n%s\n' "$2" >"$bin/$1"
  chmod +x "$bin/$1"
}

teardown() {
  [ ! -f "$BENCH_TMP/fake-google.pid" ] || kill -KILL "$(cat "$BENCH_TMP/fake-google.pid")" 2>/dev/null || true
}

@test "no action is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "an unknown action, a latency that is not milliseconds, or stop with a latency is usage" {
  run bash "$script" restart
  [ "$status" -eq 2 ]
  run bash "$script" start fast
  [ "$status" -eq 2 ]
  run bash "$script" stop 50
  [ "$status" -eq 2 ]
}

@test "start stops process-compose's fake and runs one at 50 ms by default" {
  touch "$UP"
  PC_UP=1 run bash "$script" start
  [ "$status" -eq 0 ]
  grep -q '^process-compose --port 8090 process stop fake-google$' "$CALLS"
  grep -q '^fake latency=50 port=3110$' "$CALLS"
  [[ "$output" == *"latency 50 ms (measured 51 ms)"* ]]
  kill -0 "$(cat "$BENCH_TMP/fake-google.pid")"
}

@test "start takes the latency, and BENCH_FAKE_BIN skips the cargo build" {
  run bash "$script" start 0
  [ "$status" -eq 0 ]
  grep -q '^fake latency=0 port=3110$' "$CALLS"
  ! grep -q '^cargo' "$CALLS"
}

@test "start again replaces the fake it started" {
  run bash "$script" start 50
  first=$(cat "$BENCH_TMP/fake-google.pid")
  run bash "$script" start 10
  [ "$status" -eq 0 ]
  ! kill -0 "$first" 2>/dev/null
  grep -q '^fake latency=10 port=3110$' "$CALLS"
}

@test "a fake that is neither process-compose's nor ours is left alone" {
  touch "$UP"
  run bash "$script" start
  [ "$status" -eq 1 ]
  [[ "$output" == *"not ours"* ]]
  ! grep -q '^fake ' "$CALLS"
  [ -f "$UP" ]
}

@test "stop ends our fake and hands the port back to process-compose at 0 ms" {
  run bash "$script" start 50
  pid=$(cat "$BENCH_TMP/fake-google.pid")
  PC_UP=1 run bash "$script" stop
  [ "$status" -eq 0 ]
  ! kill -0 "$pid" 2>/dev/null
  [ ! -f "$BENCH_TMP/fake-google.pid" ]
  grep -q '^process-compose --port 8090 process start fake-google$' "$CALLS"
  [[ "$output" == *"back on 3110 (latency 0)"* ]]
}

@test "stop without process-compose says to start the 0 ms fake by hand" {
  run bash "$script" stop
  [ "$status" -eq 0 ]
  [[ "$output" == *"start the 0 ms fake yourself"* ]]
}
