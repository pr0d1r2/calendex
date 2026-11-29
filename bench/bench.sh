#!/usr/bin/env bash
# The benchmark (bench:T4, bench:C3, bench:C4, D20, D32): for each build in
# turn, one running at a time, bench/run.sh (fresh database, seed, calendar
# connected through the fake OAuth), the contract suite (bench:V1), then
# every scenario `runs` times, then bench/stop.sh. The fake Google runs at
# FAKE_GOOGLE_LATENCY_MS=50 for the whole bench (root V13,
# bench/fake-google.sh) and is handed back at 0 ms at the end.
#
#   slots          bench/slots.js, constant-arrival-rate steps
#   booking        bench/booking.js, own slot per iteration; the load-%
#                  bookings are deleted before each run so runs repeat
#   race           bench/run-race.sh (bench/race.js, 50 VUs, 1 slot)
#   liveview_join  bench/liveview_join.js, Phoenix only (D32)
#
# While each run lasts, the physical footprint of the server's process
# tree (every process under the pid bench/run.sh recorded) is sampled every
# BENCH_SAMPLE_S seconds (bench:T7): macOS `footprint -f bytes -p <pid>...`
# over all of them at once, its "Summary Footprint" (or the one process's
# "Footprint" line). The kernel bills a shared copy-on-write page to one
# process only, and footprint de-duplicates objects mapped by several, so
# forked Puma workers' shared pages count once, not once per worker as a
# summed RSS would. Output, in results/<date>/ (or BENCH_OUT):
#   <build>/<scenario>-<n>.json      k6 --summary-export
#   <build>/<scenario>-<n>.row.json  the run's numbers + memory (bench/load.js)
#   <build>/<scenario>-<n>.log       k6 output; .mem the footprint samples (KiB)
#   <build>/<scenario>-<n>.cpu       CPU samples (below)
#   summary.md   median (min-max) per scenario x build
#   machine.md, versions.md, config-<build>.md (from bench/run.sh)
#
# CPU (bench:C6): every BENCH_SAMPLE_S seconds one `ps -A` gives the CPU
# seconds so far of k6's process tree, the fake Google's (the pid
# bench/fake-google.sh recorded), the server's tree and every process on
# the machine (<scenario>-<n>.cpu: time, then those four). Each step of a
# slot row (bench/slots.js gives t0_ms, warmup_s, step_s) gets
# k6_cpu_pct, fake_cpu_pct, server_cpu_pct and all_cpu_pct over its own
# window, 100 = one of `cores`; other rows get the run's mean as `cpu`.
# A step whose all_cpu_pct nears cores x 100 had no core to spare: k6, the
# fake or PostgreSQL may have set its limit, not the server alone.
#
# Contamination (bench:C6): from the fake's start to the last run,
# bench/contamination.sh samples every process above 1 % CPU and the
# TIME_WAIT sockets on the fake's port every CONTAM_SAMPLE_S (5) seconds
# (contamination.log, timewait.log; local), and its report joins them on
# times.tsv: contamination.tsv, mean bench, foreign, claude and desktop
# cores and TIME_WAIT per run and slot step. --summary rebuilds it.
#
# usage: bench/bench.sh [--smoke] [runs]   (runs default 5, bench:C3)
#        bench/bench.sh --summary          (rebuild BENCH_OUT's summary.md
#                                           and times.tsv from its rows)
#
# summary.md's header comes from the rows (bench B7): the runs, scenarios,
# slot rates, step and warm-up seconds, the rate the latency columns were
# taken at (`ref_rate`), the booking rate and the LiveView bookers; with
# --summary also the fake's latency (versions.md), the machine
# (machine.md) and the run dates, so a rebuild never restates the shell's
# environment as the run's. Notes written by hand between the title and
# the generated text ("Rebuilt from the rows", "Run of") survive a rebuild.
#
# times.tsv: start and end epoch seconds of every run and slot step.
#
# BENCH_FAKE_LATENCY_MS (default 50, root V13) is the fake Google's added
# latency: 50 decides root C17; 0 is the supplementary low-latency mode
# (bench:C7), stated in summary.md and versions.md.
#
# BENCH_BUILDS (default "rails phoenix go go-fiber") and BENCH_SCENARIOS (default
# "slots booking race liveview_join") pick a subset, in that order of
# builds; liveview_join runs for Phoenix only. A rerun of some scenarios
# goes to its own BENCH_OUT so the published run stays as it was.
#
# --smoke: 1 run, tiny durations and loads, into results/smoke/: proves the
# pipeline end to end, measures nothing. Only results/smoke/ is ever
# deleted to start afresh (bench B8): a smoke run into another BENCH_OUT
# that exists is refused, as a full run's is. Exit 0 when every build
# started, passed the contract suite and every run of every scenario
# exited 0; 1 otherwise; 2 on usage.
#
# Interrupted (INT, TERM), the bench stops what it started: samplers, the
# k6 or race run in flight with its children, the build and the fake.
#
# The contract week (bench/contract/lib.js: the Monday after next in
# Warsaw) moves at Monday 00:00 Warsaw, while bench/seed.sql placed its
# bookings around the week of the seed. A build whose Warsaw week changes
# after bench/run.sh seeded it is stopped and failed before its next run
# (bench B14): its contract and booking weeks would no longer be the
# seed's. BENCH_WEEK_CMD, a command printing the week, replaces the clock.
#
# Before every run, jobs left by earlier runs in the build's queue (Solid
# Queue, Oban or River) are deleted, not drained (bench B9): a notice job
# retries with backoff for minutes (root V6), so waiting for the queue to
# empty could outlast a run, and those retries would load the next run.
set -euo pipefail

usage() {
  echo 'usage: bench/bench.sh [--smoke] [runs] | --summary' >&2
  exit 2
}

smoke=0
summary_only=0
runs=
for arg in "$@"; do
  case "$arg" in
  --smoke) smoke=1 ;;
  --summary) summary_only=1 ;;
  *)
    if [ -n "$runs" ] || ! [[ "$arg" =~ ^[1-9][0-9]*$ ]]; then usage; fi
    runs=$arg
    ;;
  esac
done

[ "$summary_only" = 0 ] || { [ "$smoke" = 0 ] && [ -z "$runs" ]; } || usage

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
# run.sh, stop.sh, run-contract.sh, run-race.sh, fake-google.sh (bats
# points this at stubs).
sh=${BENCH_SCRIPTS:-$here}
tmp=${BENCH_TMP:-$here/tmp}
server=${CALENDEX_PG_SERVER:-postgres://postgres@localhost:5432}
builds=${BENCH_BUILDS:-rails phoenix go go-fiber}
scenarios=${BENCH_SCENARIOS:-slots booking race liveview_join}
latency=${BENCH_FAKE_LATENCY_MS:-50}
interval=${BENCH_SAMPLE_S:-1}
cooldown=${BENCH_COOLDOWN:-10}
day=$(date +%Y-%m-%d)

smoke_dir=$here/results/smoke
if [ "$smoke" = 1 ]; then
  runs=${runs:-1}
  out=${BENCH_OUT:-$smoke_dir}
  cooldown=${BENCH_COOLDOWN:-1}
  export SLOTS_RATES=${SLOTS_RATES:-5,10} SLOTS_STEP_S=${SLOTS_STEP_S:-3} SLOTS_REF_RATE=${SLOTS_REF_RATE:-5} SLOTS_WARMUP_S=${SLOTS_WARMUP_S:-2}
  export BOOKING_RATE=${BOOKING_RATE:-2} BOOKING_DURATION_S=${BOOKING_DURATION_S:-3}
  export RACE_DELAY_MS=${RACE_DELAY_MS:-3000}
  export LV_VUS=${LV_VUS:-20} LV_RAMP_S=${LV_RAMP_S:-2} LV_HOLD_S=${LV_HOLD_S:-3}
else
  runs=${runs:-5}
  out=${BENCH_OUT:-$here/results/$day}
fi

say() { echo "bench: $*" >&2; }

# The power source now, as pmset names it ("AC Power", "Battery Power").
power() {
  pmset -g batt 2>/dev/null | head -n 1 | sed "s/^Now drawing from //; s/'//g" | grep . || echo unknown
}

port_of() {
  case "$1" in
  rails) echo 3101 ;;
  phoenix) echo 3102 ;;
  go) echo 3103 ;;
  go-fiber) echo 3104 ;;
  *) return 1 ;;
  esac
}

[[ "$latency" =~ ^[0-9]+$ ]] || {
  say "BENCH_FAKE_LATENCY_MS=$latency is not whole milliseconds"
  exit 2
}
cores=$(sysctl -n hw.ncpu 2>/dev/null || nproc)
for build in $builds; do
  port_of "$build" >/dev/null || {
    say "unknown build $build in BENCH_BUILDS"
    exit 2
  }
done
[ -n "${scenarios// /}" ] || {
  say "BENCH_SCENARIOS is empty"
  exit 2
}
for name in $scenarios; do
  case "$name" in
  slots | booking | race | liveview_join) ;;
  *)
    say "unknown scenario $name in BENCH_SCENARIOS"
    exit 2
    ;;
  esac
done

# The ISO week in Warsaw, where the contract week is reckoned.
week_now() {
  if [ -n "${BENCH_WEEK_CMD:-}" ]; then
    "$BENCH_WEEK_CMD"
  else
    TZ=Europe/Warsaw date +%G-W%V
  fi
}

# The scenario names chosen, wrapped in spaces for a word match.
picked() { [[ " $scenarios " == *" $1 "* ]]; }

# Every process under the given pids, the pids included.
tree() {
  local p
  for p in "$@"; do
    echo "$p"
    # shellcheck disable=SC2046
    tree $(pgrep -P "$p" || true)
  done
}

# Physical footprint (KiB) of a process tree, shared pages once
# (bench:T7). One pid: footprint prints no summary, only its own line.
mem_kib() {
  local p args=()
  for p in $(tree "$1"); do args+=(-p "$p"); done
  { footprint -f bytes --noCategories "${args[@]}" 2>/dev/null || true; } | awk '
    /^Summary Footprint:/ { total = $3; summary = 1 }
    /\]: .*Footprint: [0-9]+ B/ { for (i = 1; i < NF; i++) if ($i == "Footprint:") one += $(i + 1) }
    END { print int((summary ? total : one) / 1024) }'
}

# Epoch seconds, to the microsecond where bash gives it. BENCH_CLOCK, a
# command printing them, replaces the clock: the bats mirror shares it
# with its ps stub, so a CPU sample and its time agree (bench B3).
now_s() {
  if [ -n "${BENCH_CLOCK:-}" ]; then
    "$BENCH_CLOCK"
    return
  fi
  local t=${EPOCHREALTIME:-$(date +%s)}
  echo "${t/,/.}"
}

# CPU seconds so far, one line: the time, then k6's tree, the fake's, the
# server's and every process's (bench:C6). A pid of 0 counts nothing.
cpu_line() {
  local now
  now=$(now_s)
  { ps -A -o pid=,ppid=,time= 2>/dev/null || true; } | awk -v t="$now" -v k="$1" -v f="$2" -v s="$3" '
    function secs(x, n, a, i, v) { n = split(x, a, ":"); for (i = 1; i <= n; i++) v = v * 60 + a[i]; return v }
    function under(p, r, d) { for (d = 0; p != "" && d < 64; d++) { if (p == r) return 1; p = up[p] } return 0 }
    { pid[NR] = $1; up[$1] = $2; c[$1] = secs($3); all += c[$1] }
    END {
      for (i = 1; i <= NR; i++) {
        p = pid[i]
        if (k && under(p, k)) K += c[p]
        if (f && under(p, f)) F += c[p]
        if (s && under(p, s)) S += c[p]
      }
      printf "%s %.2f %.2f %.2f %.2f\n", t, K, F, S, all
    }'
}

cpu_sampler=
start_cpu_sampler() {
  local k6=$1 server=$2 out=$3 fake=0
  [ ! -f "$tmp/fake-google.pid" ] || fake=$(cat "$tmp/fake-google.pid")
  (while :; do
    cpu_line "$k6" "$fake" "$server" >>"$out"
    sleep "$interval"
  done) &
  cpu_sampler=$!
}

stop_cpu_sampler() {
  [ -n "$cpu_sampler" ] || return 0
  kill "$cpu_sampler" 2>/dev/null || true
  wait "$cpu_sampler" 2>/dev/null || true
  cpu_sampler=
}

# CPU % (100 = one core) of each column of a .cpu file over each window
# "<from> <to>" (epoch seconds) on stdin, one JSON object per window:
# from the first sample at or after `from` to the last at or before `to`;
# nulls when fewer than two samples fall inside.
cpu_windows() {
  awk 'NR == FNR { T[++n] = $1; for (c = 2; c <= 5; c++) V[n, c] = $c; next }
    {
      a = 0; b = 0
      for (r = 1; r <= n; r++) { if (!a && T[r] >= $1) a = r; if (T[r] <= $2) b = r }
      if (!a || b <= a) { print "{\"k6_cpu_pct\": null, \"fake_cpu_pct\": null, \"server_cpu_pct\": null, \"all_cpu_pct\": null}"; next }
      dt = T[b] - T[a]
      printf "{\"k6_cpu_pct\": %.1f, \"fake_cpu_pct\": %.1f, \"server_cpu_pct\": %.1f, \"all_cpu_pct\": %.1f}\n",
        (V[b, 2] - V[a, 2]) / dt * 100, (V[b, 3] - V[a, 3]) / dt * 100, (V[b, 4] - V[a, 4]) / dt * 100, (V[b, 5] - V[a, 5]) / dt * 100
    }' "$1" -
}

# The row's CPU: per slot step over the step's window, else the run's mean.
add_cpu() {
  local row=$1 cpu=$2 per
  [ -s "$cpu" ] || return 0
  if jq -e '.steps and .t0_ms and .step_s' "$row" >/dev/null 2>&1; then
    per=$(jq -r '(.t0_ms / 1000 + (.warmup_s // 0)) as $s | .step_s as $d
      | range(0; .steps | length) | "\($s + . * $d) \($s + (. + 1) * $d)"' "$row" | cpu_windows "$cpu" | jq -s .)
    jq --argjson per "$per" '.steps |= [to_entries[] | .value + $per[.key]]' "$row" >"$row.tmp"
  else
    per=$(awk 'NR == 1 { a = $1 } { b = $1 } END { print a, b }' "$cpu" | cpu_windows "$cpu")
    jq --argjson per "$per" '. + {cpu: $per}' "$row" >"$row.tmp"
  fi
  mv "$row.tmp" "$row"
}

sampler=
start_sampler() {
  (while :; do
    mem_kib "$1" >>"$2"
    sleep "$interval"
  done) &
  sampler=$!
}

stop_sampler() {
  [ -n "$sampler" ] || return 0
  kill "$sampler" 2>/dev/null || true
  wait "$sampler" 2>/dev/null || true
  sampler=
}

contam=
stop_contam() {
  [ -n "$contam" ] || return 0
  kill "$contam" 2>/dev/null || true
  wait "$contam" 2>/dev/null || true
  contam=
}

current=
inflight=
# The k6 (or run-race.sh) in flight and every process under it, TERM then
# KILL: an interrupted bench left k6 loading the next build (bench B8).
# shellcheck disable=SC2329 # run by cleanup, the EXIT trap
stop_inflight() {
  [ -n "$inflight" ] || return 0
  local pids
  pids=$(tree "$inflight")
  # shellcheck disable=SC2086 # one pid per word
  kill -TERM $pids 2>/dev/null || true
  sleep "${BENCH_KILL_GRACE_S:-1}"
  # shellcheck disable=SC2086
  kill -KILL $pids 2>/dev/null || true
  wait "$inflight" 2>/dev/null || true
  inflight=
}

# shellcheck disable=SC2329 # run by the EXIT trap
cleanup() {
  stop_inflight
  stop_sampler
  stop_cpu_sampler
  stop_contam
  [ -z "$current" ] || "$sh/stop.sh" "$current" || true
  "$sh/fake-google.sh" stop || true
}

failed=0
fail() {
  say "$*"
  failed=1
}

# One run of one scenario against the running build: k6 (or run-race.sh)
# with its JSON summary and row, memory sampled throughout, the row merged
# with memory and the exit status.
scenario() {
  local build=$1 name=$2 n=$3 pid=$4
  local stem=$out/$build/$name-$n status=0 before max mean k6 started ended
  before=$(mem_kib "$pid")
  : >"$stem.mem"
  start_sampler "$pid" "$stem.mem"
  started=$(now_s)
  if [ "$name" = race ]; then
    RACE_OUT=$stem "$sh/run-race.sh" "$build" 1 >"$stem.log" 2>&1 &
    inflight=$!
    wait "$inflight" || status=$?
    inflight=
    [ ! -f "$stem-1.json" ] || mv "$stem-1.json" "$stem.json"
    [ ! -f "$stem-1.row.json" ] || mv "$stem-1.row.json" "$stem.row.json"
  else
    : >"$stem.cpu"
    k6 run --quiet --summary-export "$stem.json" \
      -e "TARGET=http://localhost:$(port_of "$build")" -e "ROW_JSON=$stem.row.json" \
      "$here/$name.js" >"$stem.log" 2>&1 &
    k6=$!
    inflight=$k6
    start_cpu_sampler "$k6" "$pid" "$stem.cpu"
    wait "$k6" || status=$?
    inflight=
    stop_cpu_sampler
  fi
  ended=$(now_s)
  stop_sampler
  # k6's --summary-export ends without a newline; the gate's final-newline
  # step refuses the published file otherwise.
  if [ -s "$stem.json" ] && [ -n "$(tail -c 1 "$stem.json")" ]; then echo >>"$stem.json"; fi
  read -r max mean < <(awk -v b="$before" '{ if ($1 > m) m = $1; s += $1; n++ } END { if (!n) { m = b; s = b; n = 1 } print m + 0, int(s / n) }' "$stem.mem")
  [ -f "$stem.row.json" ] || echo "{\"scenario\": \"$name\"}" >"$stem.row.json"
  [ "$name" = race ] || add_cpu "$stem.row.json" "$stem.cpu"
  jq --arg build "$build" --argjson n "$n" --argjson status "$status" --argjson cores "$cores" \
    --argjson before "$before" --argjson max "$max" --argjson mean "$mean" \
    --argjson started "$started" --argjson ended "$ended" \
    '. + {build: $build, run: $n, status: $status, cores: $cores,
          start_epoch_s: $started, end_epoch_s: $ended,
          error_pct: (if .error_rate == null then null else .error_rate * 100 end),
          mem_before_mib: ($before / 1024), mem_max_mib: ($max / 1024), mem_mean_mib: ($mean / 1024)}
     | if .scenario == "liveview_join" and (.joined // 0) > 0
       then . + {kib_per_booker: (($max - $before) / .joined)} else . end' \
    "$stem.row.json" >"$stem.row.tmp" && mv "$stem.row.tmp" "$stem.row.json"
  say "$build $name $n: $(grep -m1 -oE "(slots|booking|race|liveview_join) [0-9a-z]+=.*" "$stem.log" || echo 'no summary')"
  [ "$status" -eq 0 ] || fail "$build $name $n: exit $status (log ${stem#"$root"/}.log)"
}

# The build's database as bench/run.sh names it: go-fiber's is
# calendex_bench_go_fiber.
forget_load_bookings() {
  psql -X -q -d "$server/calendex_bench_${1//-/_}" -c "DELETE FROM bookings WHERE email LIKE 'load-%@example.com'" >/dev/null
}

# Jobs earlier runs left unfinished, in whichever queue the build has
# (bench B9): deleted, so their retries do not load the next run. Solid
# Queue's executions go with their job (ON DELETE CASCADE).
# shellcheck disable=SC2016 # SQL: $$ quotes a PL/pgSQL body
forget_jobs_sql='DO $$ BEGIN
  IF to_regclass($q$solid_queue_jobs$q$) IS NOT NULL THEN
    DELETE FROM solid_queue_jobs WHERE finished_at IS NULL;
  END IF;
  IF to_regclass($q$oban_jobs$q$) IS NOT NULL THEN
    DELETE FROM oban_jobs WHERE state::text NOT IN ($q$completed$q$, $q$discarded$q$, $q$cancelled$q$);
  END IF;
  IF to_regclass($q$river_job$q$) IS NOT NULL THEN
    DELETE FROM river_job WHERE state::text NOT IN ($q$completed$q$, $q$discarded$q$, $q$cancelled$q$);
  END IF;
END $$'
forget_jobs() {
  psql -X -q -v ON_ERROR_STOP=1 -d "$server/calendex_bench_${1//-/_}" -c "$forget_jobs_sql" >/dev/null
}

if [ "$summary_only" = 1 ]; then
  # Rows merged from several runs (one build at a time, each into its
  # own BENCH_OUT, then moved here): only summary.md is rebuilt.
  runs=$(jq -s 'map(.run) | max // empty' "$out"/*/*.row.json 2>/dev/null || true)
  [ -n "$runs" ] || {
    say "no rows in ${out#"$root"/}"
    exit 1
  }
elif [ "$smoke" = 1 ] && [ "$out" = "$smoke_dir" ]; then
  rm -rf "$smoke_dir"
elif [ -e "$out" ]; then
  say "${out#"$root"/} exists; move it away or set BENCH_OUT"
  exit 1
fi
if [ "$summary_only" = 0 ]; then
  mkdir -p "$out"
  say "mode $([ "$smoke" = 1 ] && echo smoke || echo full), $runs run(s) per scenario, builds: $builds, scenarios: $scenarios, into ${out#"$root"/}"
  trap cleanup EXIT
  trap 'exit 130' INT
  trap 'exit 143' TERM
  # machine.md gives the power source at both ends of the run: one sample
  # at the end missed an unplug in between (bench B5).
  power_start=$(power)
  "$sh/fake-google.sh" start "$latency"
  CONTAM_BENCH_PID=$$ BENCH_TMP=$tmp "$sh/contamination.sh" sample "$out" &
  contam=$!

  for build in $builds; do
    mkdir -p "$out/$build"
    current=$build
    seeded=$(week_now)
    if ! BENCH_RESULTS=$out "$sh/run.sh" "$build"; then
      fail "$build: bench/run.sh failed"
      "$sh/stop.sh" "$build" || true
      current=
      continue
    fi
    pid=$(cat "$tmp/$build.pid")
    if ! "$sh/run-contract.sh" "$build" --quiet >"$out/$build/contract.log" 2>&1; then
      fail "$build: contract suite red (bench:V1), no load run (log ${out#"$root"/}/$build/contract.log)"
      "$sh/stop.sh" "$build" || true
      current=
      continue
    fi
    say "$build: contract suite green"
    names=
    for name in slots booking race liveview_join; do
      picked "$name" || continue
      [ "$name" != liveview_join ] || [ "$build" = phoenix ] || continue
      names="$names $name"
    done
    for name in $names; do
      for n in $(seq 1 "$runs"); do
        if [ "$(week_now)" != "$seeded" ]; then
          fail "$build: the Warsaw week rolled over since the seed (bench B14); $name $n and the rest not run, rerun this build"
          break 2
        fi
        [ "$name" != booking ] || forget_load_bookings "$build"
        forget_jobs "$build" || say "$build: leftover jobs not deleted"
        scenario "$build" "$name" "$n" "$pid"
        sleep "$cooldown"
      done
    done
    forget_load_bookings "$build"
    "$sh/stop.sh" "$build"
    current=
  done
  stop_contam

  # --- published files (bench:C4, bench:V3) ---

  {
    echo "# Machine"
    echo
    echo "Bench run of $day (bench:C4, bench:V3)."
    echo
    echo "| item | value |"
    echo "|---|---|"
    echo "| model | $(sysctl -n hw.model 2>/dev/null || uname -m) |"
    echo "| CPU | $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -p) |"
    echo "| cores | $(sysctl -n hw.ncpu 2>/dev/null || nproc) ($(sysctl -n hw.perflevel0.physicalcpu 2>/dev/null || echo '?') performance, $(sysctl -n hw.perflevel1.physicalcpu 2>/dev/null || echo '?') efficiency) |"
    echo "| RAM | $(($(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824)) GiB |"
    echo "| OS | $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r) ($(uname -r)) |"
    echo "| power | start: $power_start; end: $(power) |"
    echo "| load generator | k6 on the same machine as the server, PostgreSQL, Mailpit and the fake Google |"
  } >"$out/machine.md"

  {
    echo "# Versions"
    echo
    echo "Bench run of $day (bench:C4, bench:V3). Each build's stack and server"
    echo "settings: \`config-<build>.md\` beside this file (root C8)."
    echo
    echo "| tool | version |"
    echo "|---|---|"
    echo "| calendex commit | $(git -C "$root" rev-parse --short HEAD 2>/dev/null || echo unknown)$(git -C "$root" diff --quiet HEAD 2>/dev/null || echo ' + uncommitted changes') |"
    echo "| k6 | $(k6 version 2>/dev/null | head -n 1) |"
    echo "| PostgreSQL | $(psql -X -At -d "$server/postgres" -c 'SHOW server_version' 2>/dev/null) |"
    echo "| Mailpit | $(mailpit version 2>/dev/null | head -n 1) |"
    echo "| fake Google | fixtures/ (Rust, $(rustc --version 2>/dev/null)), FAKE_GOOGLE_LATENCY_MS=$latency |"
    echo "| ruby | $(ruby -v 2>/dev/null) |"
    echo "| elixir | $(elixir --version 2>/dev/null | tail -n 1) |"
    echo "| go | $(go version 2>/dev/null) |"
  } >"$out/versions.md"
fi

# shellcheck disable=SC2016 # a jq program: $s, $f are jq variables
summary_jq='
def med: sort | if length == 0 then null
  elif length % 2 == 1 then .[(length - 1) / 2]
  else (.[length / 2 - 1] + .[length / 2]) / 2 end;
def r: if . >= 100 then round else (. * 10 | round) / 10 end;
def cell($f): [.[] | .[$f] | select(. != null)]
  | if length == 0 then "-" else "\(med | r) (\(min | r)-\(max | r))" end;
def tally($f): "\(map(select(.[$f] == true)) | length) of \(length)";
def order: {"rails": 0, "phoenix": 1, "go": 2, "go-fiber": 3}[.] // 9;
def row($g; $cols): $cols | map(. as $c | $g | if $c[2] == "tally" then tally($c[1]) else cell($c[1]) end) | join(" | ");
def table($s; $title; $cols):
  [.[] | select(.scenario == $s)] as $rows
  | if ($rows | length) == 0 then empty else
      "## \($title)\n\n| build | runs | " + ($cols | map(.[0]) | join(" | ")) + " |\n|"
      + ("---|" * (($cols | length) + 2)) + "\n"
      + ([$rows | group_by(.build) | sort_by(.[0].build | order)[]
          | . as $g
          | "| \($g[0].build) | \($g | length) | "
            + row($g; $cols) + " |"]
         | join("\n"))
      + "\n"
    end;
# Every slot step of every build (bench:C6): one line per build x rate.
def steps:
  [.[] | select(.scenario == "slots" and .steps) | . as $r | .steps[]
   | . + {build: $r.build, error_pct: (if .error_rate == null then null else .error_rate * 100 end)}] as $s
  | ([["p95 ms", "p95"], ["delivered /s", "achieved"], ["errors %", "error_pct"], ["degraded", "degraded"],
      ["passed", "pass", "tally"], ["k6 CPU %", "k6_cpu_pct"],
      ["fake CPU %", "fake_cpu_pct"], ["server CPU %", "server_cpu_pct"], ["all processes CPU %", "all_cpu_pct"]]) as $cols
  | if ($s | length) == 0 then empty else
      "## Slot page steps\n\nEvery step of every run; \"passed\" counts the runs whose step met bench:C5.\n"
      + "errors %: non-200 or degraded pages; degraded: 200s with `#google-notice` (bench B4).\n"
      + "CPU: 100 % = one core (bench:C6).\n\n"
      + "| build | rate /s | " + ($cols | map(.[0]) | join(" | ")) + " |\n|" + ("---|" * (($cols | length) + 2)) + "\n"
      + ([$s | group_by(.build) | sort_by(.[0].build | order)[] | group_by(.rate)[]
          | . as $g | "| \($g[0].build) | \($g[0].rate) | " + row($g; $cols) + " |"]
         | join("\n"))
      + "\n"
    end;
([.[] | select(.scenario == "slots") | .ref_rate | select(. != null)] | unique | map(tostring) | join(", ")) as $ref
| table("slots"; "Slot page (`slots.js`)" + (if $ref == "" then "" else ", latency at \($ref)/s" end);
  [["p50 ms", "p50"], ["p95 ms", "p95"], ["p99 ms", "p99"], ["max throughput /s", "throughput"],
   ["peak within budget /s", "peak"], ["errors %", "error_pct"], ["memory max MiB", "mem_max_mib"],
   ["peak at top step (lower bound)", "peak_lower_bound", "tally"]]),
steps,
table("booking"; "Single booking (`booking.js`)";
  [["POST p50 ms", "p50"], ["POST p95 ms", "p95"], ["POST p99 ms", "p99"], ["flow p95 ms", "flow_p95"],
   ["bookings /s", "throughput"], ["errors %", "error_pct"], ["memory max MiB", "mem_max_mib"]]),
table("race"; "50-way race (`race.js`)";
  [["POST p50 ms", "p50"], ["POST p95 ms", "p95"], ["POST p99 ms", "p99"], ["303", "won"], ["409", "taken"],
   ["other", "other"], ["errors %", "error_pct"], ["memory max MiB", "mem_max_mib"]]),
table("liveview_join"; "LiveView join (`liveview_join.js`, Phoenix only)";
  [["join p50 ms", "p50"], ["join p95 ms", "p95"], ["join p99 ms", "p99"], ["render p95 ms", "render_p95"],
   ["joined", "joined"], ["errors %", "error_pct"], ["memory before MiB", "mem_before_mib"],
   ["memory max MiB", "mem_max_mib"], ["KiB per booker", "kib_per_booker"]])
'

# The header's facts, one line each, from the rows (bench B7): the rows
# record what k6 ran, the shell's environment only what the next run would.
# shellcheck disable=SC2016 # a jq program
header_jq='
def order: {"slots": 0, "booking": 1, "race": 2, "liveview_join": 3}[.] // 9;
def vals(f): [.[] | f | select(. != null)] | unique;
def list(f; $sep): vals(f) | map(tostring) | join($sep);
def num: if . == (. | floor) then . else (. * 10 | round) / 10 end;
"runs\t\(map(.run // 0) | max)",
"scenarios\t\(map(.scenario) | unique | sort_by(order) | join(" "))",
"budget\t\(list(.budget_ms; ", "))",
"dates\t\(list(.start_epoch_s | select(. != null) | floor | strflocaltime("%Y-%m-%d"); ", "))",
([.[] | select(.scenario == "slots")] as $s
 | "slot_rates\t\($s | vals(.steps[]?.rate) | map(tostring) | join(","))",
   "slot_step\t\($s | list(.step_s; "/"))",
   "slot_warmup\t\($s | list(.warmup_s; "/"))",
   "slot_ref\t\($s | list(.ref_rate; ", "))"),
([.[] | select(.scenario == "booking")] as $b
 | "booking_rate\t\($b | list(.rate; "/"))",
   "booking_s\t\($b | list(.duration_s // (if (.throughput // 0) > 0 then .booked / .throughput | round else null end); "/"))"),
"lv_vus\t\([.[] | select(.scenario == "liveview_join")] | list(.vus; "/"))"
'
declare -A head=()
while IFS=$'\t' read -r key value; do
  head[$key]=$value
done < <(jq -rs "$header_jq" "$out"/*/*.row.json 2>/dev/null || true)

# The fake's latency and the machine of the run being summed up: with
# --summary, from versions.md and machine.md beside the rows, else now.
cell_of() { [ -f "$1" ] && awk -F' *\\| *' -v k="$2" '$2 == k { print $3; exit }' "$1"; }
machine="$(sysctl -n hw.model 2>/dev/null || uname -m), $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -p), $(sysctl -n hw.ncpu 2>/dev/null || nproc) cores, $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r)"
if [ "$summary_only" = 1 ]; then
  ran=$(grep -oE 'FAKE_GOOGLE_LATENCY_MS=[0-9]+' "$out/versions.md" 2>/dev/null | head -n 1 | cut -d= -f2 || true)
  latency=${ran:-$latency}
  if [ -f "$out/machine.md" ]; then
    machine="$(cell_of "$out/machine.md" model), $(cell_of "$out/machine.md" CPU), $(cell_of "$out/machine.md" cores | cut -d' ' -f1) cores, $(cell_of "$out/machine.md" OS | sed 's/ (.*//')"
  fi
fi

# Hand-written notes under the title of the summary being rebuilt.
notes=
if [ "$summary_only" = 1 ] && [ -f "$out/summary.md" ]; then
  notes=$(awk 'NR > 2 && /^(Rebuilt from the rows|Run of |SMOKE RUN)/ { exit } NR > 2 { print }' "$out/summary.md")
fi

{
  echo "# Bench summary"
  echo
  [ -z "$notes" ] || printf '%s\n\n' "$notes"
  if [ "$summary_only" = 1 ]; then
    echo "Rebuilt from the rows in this directory (\`bench.sh --summary\`, bench:T4,"
    echo "bench:V3); runs of ${head[dates]:-unknown dates}: the dates in the rows and configs."
  elif [ "$smoke" = 1 ]; then
    echo "SMOKE RUN of $day: tiny loads and durations to prove the pipeline"
    echo "(bench:T4); these numbers measure nothing and are not published."
  else
    echo "Run of $day (bench:T4, bench:V3)."
  fi
  echo
  echo "- machine: $machine: \`machine.md\`"
  echo "- versions: \`versions.md\`; server settings: \`config-<build>.md\` (root C8)"
  if [ "$latency" = 50 ]; then
    echo "- fake Google latency $latency ms (root V13); calendar connected (bench:T6)"
  else
    echo "- fake Google latency $latency ms (root V13): supplementary, root C17 decides at 50 ms (bench:C7); calendar connected (bench:T6)"
  fi
  echo "- ${head[runs]:-$runs} run(s) per scenario per build, one build running at a time (bench:C3)"
  echo "- p95 budget for peak throughput: ${head[budget]:-${P95_BUDGET_MS:-200}} ms (bench:C5)"
  echo "- scenarios: ${head[scenarios]:-$scenarios}"
  if [ -n "${head[slot_rates]:-}" ]; then
    echo "- slot page rates: ${head[slot_rates]}/s, ${head[slot_step]:-?} s each after ${head[slot_warmup]:-?} s uncounted warm-up at 20/s; latency at ${head[slot_ref]:-?}/s"
  elif [ -n "${head[slot_ref]:-}" ]; then
    echo "- slot page: latency at ${head[slot_ref]}/s"
  fi
  [ -z "${head[booking_rate]:-}" ] || echo "- booking: ${head[booking_rate]}/s for ${head[booking_s]:-?} s"
  [ -z "${head[lv_vus]:-}" ] || echo "- LiveView: ${head[lv_vus]} bookers"
  echo
  echo "Each cell: median (min-max) over the runs. Memory: physical footprint"
  echo "of the server's process tree (macOS \`footprint\`, \"Summary Footprint\" over"
  echo "every pid in the tree; shared pages counted once), sampled every $interval s;"
  echo "max = highest sample during the run (bench:T7)."
  echo
  # $(...) drops the last table's trailing blank line (final-newline step).
  tables=$(jq -rs "$summary_jq" "$out"/*/*.row.json 2>/dev/null || echo "(no rows)")
  echo "$tables"
} >"$out/summary.md"

# Start and end of every run and every slot step, epoch seconds, to line
# the runs up with other samples of the machine (bench:V3). A slot step's
# window comes from its row's t0_ms, warmup_s and step_s; a row from
# before start_epoch_s existed falls back to the same.
# shellcheck disable=SC2016 # a jq program
times_jq='
def ms: . * 1000 | round / 1000;
sort_by([({"rails": 0, "phoenix": 1, "go": 2, "go-fiber": 3}[.build] // 9), .scenario, .run])[]
| (if .t0_ms then .t0_ms / 1000 + (.warmup_s // 0) else null end) as $s
| [.build, .scenario, .run, "-",
   ((.start_epoch_s // (.t0_ms / 1000)) | ms),
   ((.end_epoch_s // ($s + (.steps | length) * .step_s)) | ms)],
  (if $s and .steps then range(0; .steps | length) as $i
     | [.build, .scenario, .run, .steps[$i].rate, ($s + $i * .step_s | ms), ($s + ($i + 1) * .step_s | ms)]
   else empty end)
| @tsv'
{
  printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s\n'
  jq -rs "$times_jq" "$out"/*/*.row.json 2>/dev/null || true
} >"$out/times.tsv"

if [ -f "$out/timewait.log" ]; then
  "$sh/contamination.sh" report "$out" >"$out/contamination.tsv" ||
    fail "contamination report failed; logs in ${out#"$root"/}"
fi

say "summary in ${out#"$root"/}/summary.md"
exit "$failed"
