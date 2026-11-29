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
  # fake-google.sh records its "fake" (a sleep) as the real one does.
  stub "$s/fake-google.sh" 'log; if [ "$1" = start ]; then sleep 30 >/dev/null 2>&1 & echo "$!" >"$BENCH_TMP/fake-google.pid"; fi'
  stub "$s/run.sh" 'log; [ "${STUB_RUN_FAIL:-}" != "$1" ] || exit 1
    if [ -n "${STUB_TREE:-}" ]; then bash -c "sleep 30 & wait" >/dev/null 2>&1 & else sleep 30 >/dev/null 2>&1 & fi; echo "$!" >"$BENCH_TMP/$1.pid"; echo "# config" >"$BENCH_RESULTS/config-$1.md"'
  stub "$s/stop.sh" 'log; [ ! -f "$BENCH_TMP/$1.pid" ] || kill "$(cat "$BENCH_TMP/$1.pid")" 2>/dev/null; rm -f "$BENCH_TMP/$1.pid"'
  stub "$s/run-contract.sh" 'log; [ "${STUB_CONTRACT_FAIL:-}" != "$1" ]'
  stub "$s/run-race.sh" 'log "$* RACE_OUT=${RACE_OUT##*/}"; echo "{\"scenario\": \"race\", \"p50\": 9, \"p95\": 10, \"p99\": 11, \"won\": 1, \"taken\": 49, \"other\": 0, \"error_rate\": 0}" >"$RACE_OUT-1.row.json"; echo "{}" >"$RACE_OUT-1.json"; echo "run 1: race 303=1 409=49 other=0"'
  # k6: the script name is the last argument; ROW_JSON and --summary-export
  # name the files to write; STUB_K6_FAIL=<scenario> exits 99 for it.
  # STUB_K6_STEPS=1: slots writes two 1 s ladder steps (5/s passes, 10/s
  # does not) timed from its start, and lasts 2.4 s so the CPU sampler sees
  # both; its pid goes to $BENCH_TMP/k6.pid for the ps stub.
  stub "$BATS_TEST_TMPDIR/bin/k6" 'name=$(basename "${@: -1}" .js); log "$name $(printf "%s\n" "$@" | grep -o "TARGET=.*")"
    echo "$$" >"$BENCH_TMP/k6.pid"
    row=$(printf "%s\n" "$@" | sed -n "s/^ROW_JSON=//p"); summary=$(printf "%s\n" "$@" | sed -n "/^--summary-export$/{n;p;}")
    printf "{}" >"$summary"
    if [ -n "${STUB_K6_STEPS:-}" ] && [ "$name" = slots ]; then
      t0=$(( ${EPOCHREALTIME/[.,]/} / 1000 + 200 ))
      echo "{\"scenario\": \"slots\", \"ref_rate\": 5, \"p50\": 1, \"p95\": 2, \"p99\": 3, \"throughput\": 10, \"peak\": 5, \"peak_lower_bound\": false, \"error_rate\": 0, \"t0_ms\": $t0, \"warmup_s\": 0, \"step_s\": 1,
        \"steps\": [{\"rate\": 5, \"achieved\": 5, \"p95\": 20, \"error_rate\": 0, \"degraded\": 0, \"pass\": true}, {\"rate\": 10, \"achieved\": 9, \"p95\": 250, \"error_rate\": 0.02, \"degraded\": 3, \"pass\": false}]}" >"$row"
      sleep 2.4
    else
      sleep "${STUB_K6_SLEEP:-0}"
      echo "{\"scenario\": \"$name\", \"p50\": 1, \"p95\": 2, \"p99\": 3, \"throughput\": 100, \"peak\": 50, \"peak_lower_bound\": true, \"joined\": 4, \"error_rate\": 0}" >"$row"
    fi
    echo "$name p50=1 p95=2"
    [ "${STUB_K6_FAIL:-}" != "$name" ] || exit 99'
  stub "$BATS_TEST_TMPDIR/bin/psql" 'log'
  # contamination.sh: sample leaves a timewait.log and lasts until killed
  # (its pid in $BENCH_TMP/contam.pid); report prints a one-line TSV.
  stub "$s/contamination.sh" 'log "$1 ${2##*/}"; if [ "$1" = sample ]; then : >"$2/timewait.log"; echo "$$" >"$BENCH_TMP/contam.pid"; exec sleep 30; fi; printf "build\\tforeign\\n"'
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

@test "machine.md samples the power source at the start of the run and at the end" {
  # pmset: AC on its first call, battery on every later one.
  stub "$BATS_TEST_TMPDIR/bin/pmset" 'if [ -f "$BENCH_TMP/pmset" ]; then src=Battery; else src=AC; : >"$BENCH_TMP/pmset"; fi
    echo "Now drawing from '"'"'$src Power'"'"'"; echo " -InternalBattery-0 (id=1)	80%; charged; 0:00 remaining present: true"'
  BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  grep -q '^| power | start: AC Power; end: Battery Power |$' "$BENCH_OUT/machine.md"
}

@test "the summary lists builds rails, phoenix, go and gives median (min-max) over runs" {
  BENCH_BUILDS="go rails" run bash "$script" --smoke 3
  [ "$status" -eq 0 ]
  [ "$(grep -c '^k6 slots TARGET=http://localhost:3101$' "$CALLS")" -eq 3 ]
  rails=$(grep -n '^| rails | 3 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  go=$(grep -n '^| go | 3 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  [ "$rails" -lt "$go" ]
}

@test "go-fiber is a build on 3104, listed after go" {
  BENCH_BUILDS="go-fiber go" run bash "$script" --smoke
  [ "$status" -eq 0 ]
  grep -q '^run.sh go-fiber$' "$CALLS"
  grep -q '^k6 slots TARGET=http://localhost:3104$' "$CALLS"
  go=$(grep -n '^| go | 1 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  fiber=$(grep -n '^| go-fiber | 1 |' "$BENCH_OUT/summary.md" | head -n 1 | cut -d: -f1)
  [ "$go" -lt "$fiber" ]
}

@test "booking rows are forgotten before each booking run and after the last" {
  BENCH_BUILDS=go run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  [ "$(grep -c "^psql .*calendex_bench_go .*DELETE FROM bookings WHERE email LIKE 'load-%@example.com'" "$CALLS")" -eq 3 ]
}

@test "go-fiber's booking rows are forgotten in calendex_bench_go_fiber, the database bench/run.sh made" {
  BENCH_BUILDS=go-fiber BENCH_SCENARIOS=booking run bash "$script" --smoke
  [ "$status" -eq 0 ]
  [ "$(grep -c "^psql .*/calendex_bench_go_fiber .*DELETE FROM bookings" "$CALLS")" -eq 2 ]
  ! grep -q 'calendex_bench_go-fiber' "$CALLS"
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

@test "the header and the slot title state the rows' rates and reference rate, not the shell's (bench B7)" {
  STUB_K6_STEPS=1 SLOTS_RATES=25,50 SLOTS_REF_RATE=50 BENCH_SCENARIOS=slots BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  grep -qx -- '- slot page rates: 5,10/s, 1 s each after 0 s uncounted warm-up at 20/s; latency at 5/s' "$BENCH_OUT/summary.md"
  grep -qx '## Slot page (`slots.js`), latency at 5/s' "$BENCH_OUT/summary.md"
  ! grep -q '50/s' "$BENCH_OUT/summary.md"
}

# Rows as a published run leaves them (bench:C4), for --summary: two runs
# of a 6400-12800 ladder at 0 ms, whose reference rate is 6400 (bench B7).
published_rows() {
  mkdir -p "$BENCH_OUT/go"
  for n in 1 2; do
    p95=$((n * 10))
    echo "{\"scenario\": \"slots\", \"build\": \"go\", \"run\": $n, \"budget_ms\": 200, \"ref_rate\": 6400, \"p50\": 1, \"p95\": $p95, \"p99\": 3,
      \"throughput\": 6400, \"peak\": 6400, \"peak_lower_bound\": false, \"error_rate\": 0, \"error_pct\": 0, \"warmup_s\": 15, \"step_s\": 30,
      \"start_epoch_s\": 1796178063, \"t0_ms\": 1796178063000,
      \"steps\": [{\"rate\": 6400, \"achieved\": 6400, \"p95\": $p95, \"error_rate\": 0, \"degraded\": 0, \"pass\": true},
                {\"rate\": 12800, \"achieved\": 11000, \"p95\": 300, \"error_rate\": 0.004, \"degraded\": $n, \"pass\": false}]}" >"$BENCH_OUT/go/slots-$n.row.json"
    echo "{\"scenario\": \"booking\", \"build\": \"go\", \"run\": $n, \"budget_ms\": 200, \"rate\": 5, \"booked\": 150, \"throughput\": 5, \"p95\": 60, \"error_pct\": 0}" >"$BENCH_OUT/go/booking-$n.row.json"
  done
  printf '| tool | version |\n|---|---|\n| fake Google | fixtures/ (Rust), FAKE_GOOGLE_LATENCY_MS=0 |\n' >"$BENCH_OUT/versions.md"
  printf '| item | value |\n|---|---|\n| model | Mac0,1 |\n| CPU | Test M0 |\n| cores | 4 (2 performance, 2 efficiency) |\n| OS | macOS 1.2 (3.4.5) |\n' >"$BENCH_OUT/machine.md"
}

@test "--summary takes the latency, machine, dates, ladder and booking load from the run's files, not the shell (bench B7)" {
  published_rows
  BENCH_FAKE_LATENCY_MS=50 SLOTS_REF_RATE=50 BOOKING_RATE=9 run bash "$script" --summary
  [ "$status" -eq 0 ]
  sum=$BENCH_OUT/summary.md
  grep -q '^- fake Google latency 0 ms (root V13): supplementary' "$sum"
  grep -qx -- '- machine: Mac0,1, Test M0, 4 cores, macOS 1.2: `machine.md`' "$sum"
  grep -q "^bench:V3); runs of $(jq -nr "1796178063 | strflocaltime(\"%Y-%m-%d\")"):" "$sum"
  grep -qx -- '- slot page rates: 6400,12800/s, 30 s each after 15 s uncounted warm-up at 20/s; latency at 6400/s' "$sum"
  grep -qx -- '- booking: 5/s for 30 s' "$sum"
  grep -qx -- '- scenarios: slots booking' "$sum"
  grep -qx -- '- p95 budget for peak throughput: 200 ms (bench:C5)' "$sum"
  grep -qx '## Slot page (`slots.js`), latency at 6400/s' "$sum"
}

@test "a cell is the median of an even count of runs: the mean of the middle two (bench:C3)" {
  published_rows
  run bash "$script" --summary
  [ "$status" -eq 0 ]
  # p95 10 and 20 over two runs: 15 (10-20).
  grep -q '^| go | 2 | 1 (1-1) | 15 (10-20) |' "$BENCH_OUT/summary.md"
  # step 12800: errors 0.4 %, degraded 1 and 2 -> 1.5.
  grep -qx '| go | 12800 | 300 (300-300) | 11000 (11000-11000) | 0.4 (0.4-0.4) | 1.5 (1-2) | 0 of 2 | - | - | - | - |' "$BENCH_OUT/summary.md"
}

@test "--summary rewrites only summary.md and times.tsv beside the rows" {
  published_rows
  find "$BENCH_OUT" -type f -exec shasum {} + | sort >"$BATS_TEST_TMPDIR/before"
  run bash "$script" --summary
  [ "$status" -eq 0 ]
  find "$BENCH_OUT" -type f ! -name summary.md ! -name times.tsv -exec shasum {} + | sort >"$BATS_TEST_TMPDIR/after"
  diff "$BATS_TEST_TMPDIR/before" "$BATS_TEST_TMPDIR/after"
}

@test "smoke into an existing BENCH_OUT outside results/smoke is refused, nothing deleted (bench B8)" {
  mkdir -p "$BENCH_OUT"
  echo keep >"$BENCH_OUT/keep.txt"
  run bash "$script" --smoke
  [ "$status" -eq 1 ]
  [[ "$output" == *"exists"* ]]
  [ "$(cat "$BENCH_OUT/keep.txt")" = keep ]
  [ ! -s "$CALLS" ]
}

@test "TERM mid-run stops the k6 in flight, the build and the fake (bench B8)" {
  STUB_K6_SLEEP=30 BENCH_KILL_GRACE_S=0 BENCH_SCENARIOS=booking BENCH_BUILDS=go bash "$script" --smoke 3>&- &
  bench_pid=$!
  for _ in $(seq 100); do [ ! -s "$BENCH_TMP/k6.pid" ] || break; sleep 0.1; done
  k6=$(cat "$BENCH_TMP/k6.pid")
  kill -0 "$k6"
  kill -TERM "$bench_pid"
  wait "$bench_pid" || true
  ! kill -0 "$k6" 2>/dev/null
  grep -q '^stop.sh go$' "$CALLS"
  [ "$(tail -n 1 "$CALLS")" = "fake-google.sh stop" ]
}

@test "leftover jobs of every queue are deleted before each run of every scenario (bench B9)" {
  BENCH_SCENARIOS="booking race" BENCH_BUILDS=go run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  [ "$(grep -c 'DELETE FROM river_job' "$CALLS")" -eq 4 ]
  [ "$(grep -c 'DELETE FROM oban_jobs' "$CALLS")" -eq 4 ]
  [ "$(grep -c 'DELETE FROM solid_queue_jobs WHERE finished_at IS NULL' "$CALLS")" -eq 4 ]
}

@test "the slot table counts the runs whose peak is the top step: a lower bound (bench:C6)" {
  BENCH_SCENARIOS=slots BENCH_BUILDS=go run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  grep -q 'peak at top step (lower bound)' "$BENCH_OUT/summary.md"
  grep -q '^| go | 2 | .* | 2 of 2 |$' "$BENCH_OUT/summary.md"
}

@test "BENCH_FAKE_LATENCY_MS=0 starts the fake at 0 ms and marks the run supplementary (bench:C7)" {
  BENCH_FAKE_LATENCY_MS=0 BENCH_SCENARIOS=booking BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  [ "$(head -n 1 "$CALLS")" = "fake-google.sh start 0" ]
  grep -q '^- fake Google latency 0 ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7)' "$BENCH_OUT/summary.md"
}

@test "--summary rebuilds summary.md from the rows already in BENCH_OUT and runs nothing but the contamination report" {
  BENCH_SCENARIOS="slots booking" BENCH_BUILDS="go rails" run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  cp "$BENCH_OUT/summary.md" "$BATS_TEST_TMPDIR/summary.before"
  rm "$BENCH_OUT/summary.md"
  : >"$CALLS"
  BENCH_SCENARIOS="slots booking" run bash "$script" --summary
  [ "$status" -eq 0 ]
  # Nothing runs but the contamination report, rebuilt from the logs.
  [ "$(cat "$CALLS")" = "contamination.sh report out" ]
  grep -q '^| rails | 2 |' "$BENCH_OUT/summary.md"
  grep -q '^| go | 2 |' "$BENCH_OUT/summary.md"
  grep -q '^## Single booking' "$BENCH_OUT/summary.md"
  grep -q '^- 2 run(s) per scenario per build' "$BENCH_OUT/summary.md"
  grep -q '^Rebuilt from the rows in this directory' "$BENCH_OUT/summary.md"
}

@test "every run and every slot step gets start and end epoch seconds in times.tsv" {
  STUB_K6_STEPS=1 BENCH_SCENARIOS="slots race" BENCH_BUILDS=go run bash "$script" --smoke
  [ "$status" -eq 0 ]
  t=$BENCH_OUT/times.tsv
  [ "$(head -n 1 "$t")" = "$(printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s')" ]
  jq -e '(.start_epoch_s | type == "number") and .end_epoch_s > .start_epoch_s' "$BENCH_OUT/go/race-1.row.json"
  awk -F'\t' '$1 == "go" && $2 == "race" && $3 == 1 && $4 == "-" && $6 > $5 { ok = 1 } END { exit !ok }' "$t"
  awk -F'\t' '$2 == "slots" && $4 == "-" { run = 1 } $2 == "slots" && $4 == 5 { s5 = $5; e5 = $6 } $2 == "slots" && $4 == 10 { s10 = $5 }
    function near(a, b) { return a - b < 0.01 && b - a < 0.01 }
    END { exit !(run && near(e5 - s5, 1) && near(s10, e5)) }' "$t"
}

@test "the contamination sampler runs from the fake's start to the bench's end; its report lands beside times.tsv" {
  BENCH_BUILDS=go BENCH_SCENARIOS=booking run bash "$script" --smoke
  [ "$status" -eq 0 ]
  [ "$(sed -n 2p "$CALLS")" = "contamination.sh sample out" ]
  stop=$(grep -n '^stop.sh go$' "$CALLS" | cut -d: -f1)
  report=$(grep -n '^contamination.sh report out$' "$CALLS" | cut -d: -f1)
  [ "$report" -gt "$stop" ]
  [ "$(cat "$BENCH_OUT/contamination.tsv")" = "$(printf 'build\tforeign')" ]
  ! kill -0 "$(cat "$BENCH_TMP/contam.pid")" 2>/dev/null
}

@test "--summary without an existing BENCH_OUT, or with a run count, is refused" {
  run bash "$script" --summary
  [ "$status" -eq 1 ]
  [[ "$output" == *"no rows"* ]]
  run bash "$script" --summary 3
  [ "$status" -eq 2 ]
}

@test "a fake latency that is not whole milliseconds is refused before anything runs" {
  BENCH_FAKE_LATENCY_MS=fast run bash "$script" --smoke
  [ "$status" -eq 2 ]
  [ ! -s "$CALLS" ]
}

# ps: CPU time grows with the injected clock from the first call, per
# process: k6 2 s/s, the fake 1, the server 3 plus a child of it 3 (its
# tree 6), one unrelated process 1; so every process together 10.
# BENCH_CLOCK (bench.sh's now_s) prints the wall clock cut to 10 ms and
# keeps it in clock.last; ps reads that same time, not its own, so a
# sample's CPU and its time agree however late ps starts (bench B3), and
# whole rates of 10 ms steps leave nothing for ps's 10 ms format to round.
cpu_ps() {
  stub "$BATS_TEST_TMPDIR/bin/clock" 't=${EPOCHREALTIME/,/.}; t=${t%????}; echo "$t" >"$BATS_TEST_TMPDIR/clock.last"; echo "$t"'
  export BENCH_CLOCK=$BATS_TEST_TMPDIR/bin/clock
  stub "$BATS_TEST_TMPDIR/bin/ps" 'now=$(cat "$BATS_TEST_TMPDIR/clock.last")
    [ -f "$BATS_TEST_TMPDIR/ps.t0" ] || echo "$now" >"$BATS_TEST_TMPDIR/ps.t0"
    e=$(awk -v a="$(cat "$BATS_TEST_TMPDIR/ps.t0")" -v b="$now" "BEGIN { print b - a }")
    line() { awk -v p="$1" -v q="$2" -v e="$e" -v f="$3" "BEGIN { x = e * f; printf \"%d %d %d:%05.2f\n\", p, q, int(x / 60), x - 60 * int(x / 60) }"; }
    k6=$(cat "$BENCH_TMP/k6.pid" 2>/dev/null || echo 2); fake=$(cat "$BENCH_TMP/fake-google.pid"); server=$(cat "$BENCH_TMP/go.pid" 2>/dev/null || echo 3)
    line 1 0 1; line "$k6" 1 2; line "$fake" 1 1; line "$server" 1 3; line 99999 "$server" 3'
}

@test "slot rows carry each step's CPU: k6, fake, server tree, every process (bench:C6)" {
  cpu_ps
  STUB_K6_STEPS=1 BENCH_SCENARIOS=slots BENCH_BUILDS=go BENCH_SAMPLE_S=0.05 run bash "$script" --smoke
  [ "$status" -eq 0 ]
  row=$BENCH_OUT/go/slots-1.row.json
  [ -s "$BENCH_OUT/go/slots-1.cpu" ]
  jq -e '.steps | length == 2' "$row"
  exact() { jq -e --arg f "$1" --argjson want "$2" 'all(.steps[]; .[$f] == $want)' "$row"; }
  exact k6_cpu_pct 200
  exact fake_cpu_pct 100
  exact server_cpu_pct 600
  exact all_cpu_pct 1000
  jq -e '.cores > 0' "$row"
}

@test "the summary lists every slot step per build: p95, delivered, passes, CPU (bench:C6)" {
  cpu_ps
  STUB_K6_STEPS=1 BENCH_SCENARIOS=slots BENCH_BUILDS=go BENCH_SAMPLE_S=0.05 run bash "$script" --smoke 2
  [ "$status" -eq 0 ]
  grep -q '^## Slot page steps' "$BENCH_OUT/summary.md"
  grep -q '^| build | rate /s | p95 ms | delivered /s | errors % | degraded | passed | k6 CPU % | fake CPU % | server CPU % | all processes CPU % |$' "$BENCH_OUT/summary.md"
  grep -q '^| go | 5 | 20 (20-20) | 5 (5-5) | 0 (0-0) | 0 (0-0) | 2 of 2 | 200 (200-200) | 100 (100-100) | 600 (600-600) | 1000 (1000-1000) |$' "$BENCH_OUT/summary.md"
  # M6: the failed step shows why: 2 % errors, 3 degraded pages.
  grep -q '^| go | 10 | 250 (250-250) | 9 (9-9) | 2 (2-2) | 3 (3-3) | 0 of 2 | ' "$BENCH_OUT/summary.md"
}

@test "a booking row carries the run's mean CPU" {
  cpu_ps
  STUB_K6_SLEEP=0.5 BENCH_SCENARIOS=booking BENCH_BUILDS=go BENCH_SAMPLE_S=0.05 run bash "$script" --smoke
  [ "$status" -eq 0 ]
  jq -e '.cpu | has("k6_cpu_pct") and has("server_cpu_pct") and has("all_cpu_pct")' "$BENCH_OUT/go/booking-1.row.json"
}

@test "a Warsaw week that rolls over after the seed stops that build before its next run (bench B14)" {
  # The week reads W01 for the seed and the first run, W02 from then on.
  stub "$BATS_TEST_TMPDIR/bin/week" 'n=$(cat "$BENCH_TMP/weeks" 2>/dev/null || echo 0); echo $((n + 1)) >"$BENCH_TMP/weeks"; if [ "$n" -lt 2 ]; then echo 2026-W01; else echo 2026-W02; fi'
  BENCH_WEEK_CMD=$BATS_TEST_TMPDIR/bin/week BENCH_SCENARIOS=booking BENCH_BUILDS=go run bash "$script" --smoke 3
  [ "$status" -eq 1 ]
  [[ "$output" == *"go: the Warsaw week rolled over since the seed (bench B14); booking 2"* ]]
  [ "$(grep -c '^k6 booking ' "$CALLS")" -eq 1 ]
  grep -q '^stop.sh go$' "$CALLS"
}
