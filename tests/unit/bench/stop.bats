#!/usr/bin/env bats
# Mirror of bench/stop.sh (bench:T2, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/stop.sh"
  export BENCH_TMP="$BATS_TEST_TMPDIR/tmp"
  mkdir -p "$BENCH_TMP"
}

teardown() {
  [ -z "${child:-}" ] || kill -KILL "$child" 2>/dev/null || true
}

@test "no build is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "unknown build is refused with usage" {
  run bash "$script" django
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "no pid file means not running" {
  run bash "$script" rails
  [ "$status" -eq 0 ]
  [[ "$output" == *"not running"* ]]
}

@test "a pid that is gone only removes the pid file" {
  sleep 0 &
  wait "$!"
  echo "$!" >"$BENCH_TMP/go.pid"
  run bash "$script" go
  [ "$status" -eq 0 ]
  [[ "$output" == *"already gone"* ]]
  [ ! -f "$BENCH_TMP/go.pid" ]
}

@test "go-fiber is a build of its own, with its own pid file" {
  run bash "$script" go-fiber
  [ "$status" -eq 0 ]
  [[ "$output" == *"go-fiber: not running (no $BENCH_TMP/go-fiber.pid)"* ]]
}

@test "a running server gets TERM and its pid file goes" {
  sleep 60 &
  child=$!
  echo "$child" >"$BENCH_TMP/phoenix.pid"
  run bash "$script" phoenix
  [ "$status" -eq 0 ]
  [[ "$output" == *"stopped pid $child"* ]]
  ! kill -0 "$child" 2>/dev/null
  [ ! -f "$BENCH_TMP/phoenix.pid" ]
}

@test "a server that ignores TERM gets KILL after the timeout" {
  bash -c 'trap "" TERM; exec sleep 60' &
  child=$!
  echo "$child" >"$BENCH_TMP/rails.pid"
  BENCH_STOP_TIMEOUT=1 run bash "$script" rails
  [ "$status" -eq 0 ]
  [[ "$output" == *"KILL"* ]]
  sleep 0.2
  ! kill -0 "$child" 2>/dev/null
}

# A server as bench/run.sh starts it: the leader of its own process group
# (job control), with two children in that group, as Puma's workers are.
group_server() {
  set -m
  bash -c "$1"' sleep 60 & sleep 60 & wait' &
  child=$!
  set +m
  for _ in $(seq 50); do [ "$(pgrep -g "$child" | wc -l)" -ge 3 ] && break; sleep 0.1; done
  members=$(pgrep -g "$child")
}

@test "the whole process group stops, the server's children too (bench B10)" {
  group_server ''
  echo "$child" >"$BENCH_TMP/rails.pid"
  run bash "$script" rails
  [ "$status" -eq 0 ]
  [ "$(echo "$members" | wc -w)" -ge 3 ]
  for p in $members; do ! kill -0 "$p" 2>/dev/null; done
  [ ! -f "$BENCH_TMP/rails.pid" ]
}

@test "a child that outlives its leader keeps the stop waiting, then gets KILL (bench B10)" {
  # Every member ignores TERM, as a stuck worker does.
  group_server 'trap "" TERM;'
  echo "$child" >"$BENCH_TMP/go.pid"
  BENCH_STOP_TIMEOUT=1 run bash "$script" go
  [ "$status" -eq 0 ]
  [[ "$output" == *"KILL"* ]]
  sleep 0.2
  for p in $members; do ! kill -0 "$p" 2>/dev/null; done
}
