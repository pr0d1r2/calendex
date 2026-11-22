#!/usr/bin/env bats
# Mirror of bench/bench.sh (bench:T4, bench:C3, bench:C4, paradigm/V30).
# run.sh, stop.sh, run-contract.sh, run-race.sh and fake-google.sh are
# stubs (BENCH_SCRIPTS) that log their calls; run.sh's "server" is a sleep
# whose pid it records. k6 and psql are stubs; k6 writes the row and
# summary its arguments name. jq is the real one.

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/bench.sh"
  bench=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)
  export BENCH_TMP="$BATS_TEST_TMPDIR/tmp" BENCH_OUT="$BATS_TEST_TMPDIR/out"
  export BENCH_SCRIPTS="$BATS_TEST_TMPDIR/scripts" BENCH_COOLDOWN=0 BENCH_SAMPLE_S=0.1
  export CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$BENCH_TMP" "$BENCH_SCRIPTS" "$BATS_TEST_TMPDIR/bin"
  : >"$CALLS"
  s=$BENCH_SCRIPTS
  stub "$s/fake-google.sh" 'log'
  stub "$s/run.sh" 'log; [ "${STUB_RUN_FAIL:-}" != "$1" ] || exit 1
    if [ -n "${STUB_TREE:-}" ]; then bash -c "sleep 30 & wait" >/dev/null 2>&1 & else sleep 30 >/dev/null 2>&1 & fi; echo "$!" >"$BENCH_TMP/$1.pid"; echo "# config" >"$BENCH_RESULTS/config-$1.md"'
  stub "$s/stop.sh" 'log; [ ! -f "$BENCH_TMP/$1.pid" ] || kill "$(cat "$BENCH_TMP/$1.pid")" 2>/dev/null; rm -f "$BENCH_TMP/$1.pid"'
  stub "$s/run-contract.sh" 'log; [ "${STUB_CONTRACT_FAIL:-}" != "$1" ]'
  stub "$s/run-race.sh" 'log "$* RACE_OUT=${RACE_OUT##*/}"; echo "{\"scenario\": \"race\", \"p50\": 9, \"p95\": 10, \"p99\": 11, \"won\": 1, \"taken\": 49, \"other\": 0, \"error_rate\": 0}" >"$RACE_OUT-1.row.json"; echo "{}" >"$RACE_OUT-1.json"; echo "run 1: race 303=1 409=49 other=0"'
  # k6: the script name is the last argument; ROW_JSON and --summary-export
  # name the files to write; STUB_K6_FAIL=<scenario> exits 99 for it.
  stub "$BATS_TEST_TMPDIR/bin/k6" 'name=$(basename "${@: -1}" .js); log "$name $(printf "%s\n" "$@" | grep -o "TARGET=.*")"
    row=$(printf "%s\n" "$@" | sed -n "s/^ROW_JSON=//p"); summary=$(printf "%s\n" "$@" | sed -n "/^--summary-export$/{n;p;}")
    printf "{}" >"$summary"
    echo "{\"scenario\": \"$name\", \"p50\": 1, \"p95\": 2, \"p99\": 3, \"throughput\": 100, \"peak\": 50, \"joined\": 4, \"error_rate\": 0}" >"$row"
    echo "$name p50=1 p95=2"
    [ "${STUB_K6_FAIL:-}" != "$name" ] || exit 99'
  stub "$BATS_TEST_TMPDIR/bin/psql" 'log'
  # footprint (macOS): 10 MiB per -p pid; with two or more pids a
  # de-duplicated "Summary Footprint" of 7 MiB, less than their sum, as
  # shared pages are counted once. STUB_FP_FAIL=1 exits 66 (pid gone).
  stub "$BATS_TEST_TMPDIR/bin/footprint" '[ -z "${STUB_FP_FAIL:-}" ] || exit 66
    n=0; while [ "$#" -gt 0 ]; do if [ "$1" = -p ]; then n=$((n + 1)); echo "proc [$2]: 64-bit    Footprint: 10485760 B (16384 bytes per page)"; shift; fi; shift; done
    [ "$n" -lt 2 ] || echo "Summary Footprint: 7340032 B"'
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

stub() {
  printf '#!/usr/bin/env bash\nargs="$*"\nlog() { echo "$(basename "$0") ${*:-$args}" >>"$CALLS"; }\n%s\n' "$2" >"$1"
  chmod +x "$1"
}

teardown() {
  for f in "$BENCH_TMP"/*.pid; do
    [ -f "$f" ] && kill -KILL "$(cat "$f")" 2>/dev/null || true
  done
}

@test "a run count that is not a positive integer, two counts, or an unknown flag is usage" {
  run bash "$script" 0
  [ "$status" -eq 2 ]
  run bash "$script" 2 3
  [ "$status" -eq 2 ]
  run bash "$script" --fast
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "an unknown build in BENCH_BUILDS is refused before anything runs" {
  BENCH_BUILDS="rails django" run bash "$script" --smoke
  [ "$status" -eq 2 ]
  [ ! -s "$CALLS" ]
}

@test "a full run refuses to overwrite an existing results directory" {
  mkdir -p "$BENCH_OUT"
  run bash "$script" 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"exists"* ]]
  [ ! -s "$CALLS" ]
}

@test "smoke: fake Google at 50 ms, one build at a time, every scenario, fake handed back" {
  BENCH_BUILDS="go phoenix" run bash "$script" --smoke
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$CALLS")" = "fake-google.sh start 50" ]
  [ "$(tail -n 1 "$CALLS")" = "fake-google.sh stop" ]
  # go fully stops before phoenix starts.
  stop_go=$(grep -n '^stop.sh go$' "$CALLS" | head -n 1 | cut -d: -f1)
  run_phoenix=$(grep -n '^run.sh phoenix$' "$CALLS" | cut -d: -f1)
  [ "$stop_go" -lt "$run_phoenix" ]
  grep -q '^run-contract.sh go --quiet$' "$CALLS"
  grep -q '^k6 slots TARGET=http://localhost:3103$' "$CALLS"
  grep -q '^k6 booking TARGET=http://localhost:3103$' "$CALLS"
  grep -q '^run-race.sh go 1 RACE_OUT=race-1$' "$CALLS"
  grep -q '^k6 liveview_join TARGET=http://localhost:3102$' "$CALLS"
  ! grep -q '^k6 liveview_join TARGET=http://localhost:3103$' "$CALLS"
}

@test "smoke: rows carry build, run, status and memory; summary tables per scenario" {
  BENCH_BUILDS="go phoenix" run bash "$script" --smoke
  [ "$status" -eq 0 ]
  for f in go/slots-1 go/booking-1 go/race-1 phoenix/liveview_join-1; do
    [ -f "$BENCH_OUT/$f.json" ]
    jq -e '.build and .run == 1 and .status == 0 and (.mem_max_mib | type == "number")' "$BENCH_OUT/$f.row.json"
    [ -s "$BENCH_OUT/$f.mem" ]
    # k6 writes its summary without a final newline; bench.sh adds it.
    [ -z "$(tail -c 1 "$BENCH_OUT/$f.json")" ]
  done
  grep -q 'memory max MiB' "$BENCH_OUT/summary.md"
  # one final newline, no trailing blank line
  [ -z "$(tail -c 1 "$BENCH_OUT/summary.md")" ] && [ -n "$(tail -n 1 "$BENCH_OUT/summary.md")" ]
  ! grep -q 'RSS' "$BENCH_OUT/summary.md"
  jq -e '.kib_per_booker | type == "number"' "$BENCH_OUT/phoenix/liveview_join-1.row.json"
  grep -q '^SMOKE RUN' "$BENCH_OUT/summary.md"
  grep -q '^## Slot page' "$BENCH_OUT/summary.md"
  grep -q '^| go | 1 | 1 (1-1) | 2 (2-2) | 3 (3-3) | 100 (100-100) | 50 (50-50) | 0 (0-0) |' "$BENCH_OUT/summary.md"
  grep -q '^## LiveView join' "$BENCH_OUT/summary.md"
  [ -f "$BENCH_OUT/machine.md" ]
  [ -f "$BENCH_OUT/versions.md" ]
  [ -f "$BENCH_OUT/config-go.md" ]
}

@test "the summary lists builds rails, phoenix, go and gives median (min-max) over runs" {
  BENCH_BUILDS="go rails" run bash "$script" --smoke 3
  [ "$status" -eq 0 ]
  [ "$(grep -c '^k6 slots TARGET=http://localhost:3101$' "$CALLS")" -eq 3 ]
  rails=$(grep -n '^| rails | 3 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  go=$(grep -n '^| go | 3 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  [ "$rails" -lt "$go" ]
}

@test "booking rows are forgotten before each booking run and after the last" {
  BENCH_BUILDS=go run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  [ "$(grep -c "^psql .*calendex_bench_go .*DELETE FROM bookings WHERE email LIKE 'load-%@example.com'" "$CALLS")" -eq 3 ]
}

@test "a red contract suite skips that build's load runs and fails the bench" {
  STUB_CONTRACT_FAIL=go BENCH_BUILDS="go phoenix" run bash "$script" --smoke
  [ "$status" -eq 1 ]
  [[ "$output" == *"contract suite red"* ]]
  ! grep -q 'TARGET=http://localhost:3103' "$CALLS"
  grep -q '^stop.sh go$' "$CALLS"
  grep -q '^k6 slots TARGET=http://localhost:3102$' "$CALLS"
}

@test "a build that does not start is skipped and fails the bench" {
  STUB_RUN_FAIL=rails BENCH_BUILDS="rails go" run bash "$script" --smoke
  [ "$status" -eq 1 ]
  [[ "$output" == *"rails: bench/run.sh failed"* ]]
  grep -q '^k6 slots TARGET=http://localhost:3103$' "$CALLS"
}

@test "a failed scenario run is kept, fails the bench and the rest still runs" {
  STUB_K6_FAIL=slots BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 1 ]
  [[ "$output" == *"go slots 1: exit 99"* ]]
  jq -e '.status == 99' "$BENCH_OUT/go/slots-1.row.json"
  grep -q '^k6 booking TARGET=http://localhost:3103$' "$CALLS"
  [ "$(tail -n 1 "$CALLS")" = "fake-google.sh stop" ]
}

@test "memory is footprint of the one server process: its own Footprint line" {
  BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  jq -e '.mem_max_mib == 10 and .mem_before_mib == 10 and .mem_mean_mib == 10' "$BENCH_OUT/go/slots-1.row.json"
  grep -qx 10240 "$BENCH_OUT/go/slots-1.mem"
}

@test "memory of a process tree is footprint's de-duplicated summary, not the per-process sum" {
  STUB_TREE=1 BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  jq -e '.mem_max_mib == 7' "$BENCH_OUT/go/slots-1.row.json"
  ! grep -qx 20480 "$BENCH_OUT/go/slots-1.mem"
}

@test "a footprint that cannot read the tree gives 0, not a failed bench" {
  STUB_FP_FAIL=1 BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  jq -e '.mem_max_mib == 0' "$BENCH_OUT/go/slots-1.row.json"
}

@test "BENCH_SCENARIOS runs only the scenarios it names, for every build" {
  BENCH_SCENARIOS="booking race" BENCH_BUILDS="rails phoenix go" run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  ! grep -q '^k6 slots ' "$CALLS"
  ! grep -q '^k6 liveview_join ' "$CALLS"
  for port in 3101 3102 3103; do
    [ "$(grep -c "^k6 booking TARGET=http://localhost:$port$" "$CALLS")" -eq 2 ]
  done
  [ "$(grep -c '^run-race.sh ' "$CALLS")" -eq 6 ]
  grep -q '^## Single booking' "$BENCH_OUT/summary.md"
  grep -q '^## 50-way race' "$BENCH_OUT/summary.md"
  ! grep -q '^## Slot page' "$BENCH_OUT/summary.md"
  grep -q '^- scenarios: booking race$' "$BENCH_OUT/summary.md"
  ! grep -q '^- slot page rates' "$BENCH_OUT/summary.md"
  # one build at a time still: rails stops before phoenix starts.
  stop_rails=$(grep -n '^stop.sh rails$' "$CALLS" | head -n 1 | cut -d: -f1)
  run_phoenix=$(grep -n '^run.sh phoenix$' "$CALLS" | cut -d: -f1)
  [ "$stop_rails" -lt "$run_phoenix" ]
}

@test "BENCH_SCENARIOS=liveview_join skips the builds it does not apply to" {
  BENCH_SCENARIOS=liveview_join BENCH_BUILDS="go phoenix" run bash "$script" --smoke
  [ "$status" -eq 0 ]
  grep -q '^k6 liveview_join TARGET=http://localhost:3102$' "$CALLS"
  ! grep -q 'TARGET=http://localhost:3103' "$CALLS"
}

@test "an unknown or empty BENCH_SCENARIOS is refused before anything runs" {
  BENCH_SCENARIOS="booking soak" run bash "$script" --smoke
  [ "$status" -eq 2 ]
  [[ "$output" == *"unknown scenario soak"* ]]
  [ ! -s "$CALLS" ]
  BENCH_SCENARIOS=" " run bash "$script" --smoke
  [ "$status" -eq 2 ]
  [ ! -s "$CALLS" ]
}
