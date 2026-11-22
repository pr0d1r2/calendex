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
#   summary.md   median (min-max) per scenario x build
#   machine.md, versions.md, config-<build>.md (from bench/run.sh)
#
# usage: bench/bench.sh [--smoke] [runs]   (runs default 5, bench:C3)
#
# BENCH_BUILDS (default "rails phoenix go") and BENCH_SCENARIOS (default
# "slots booking race liveview_join") pick a subset, in that order of
# builds; liveview_join runs for Phoenix only. A rerun of some scenarios
# goes to its own BENCH_OUT so the published run stays as it was.
#
# --smoke: 1 run, tiny durations and loads, into results/smoke/: proves the
# pipeline end to end, measures nothing. Exit 0 when every build started,
# passed the contract suite and every run of every scenario exited 0;
# 1 otherwise; 2 on usage.
set -euo pipefail

usage() {
  echo 'usage: bench/bench.sh [--smoke] [runs]' >&2
  exit 2
}

smoke=0
runs=
for arg in "$@"; do
  case "$arg" in
  --smoke) smoke=1 ;;
  *)
    if [ -n "$runs" ] || ! [[ "$arg" =~ ^[1-9][0-9]*$ ]]; then usage; fi
    runs=$arg
    ;;
  esac
done

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
# run.sh, stop.sh, run-contract.sh, run-race.sh, fake-google.sh (bats
# points this at stubs).
sh=${BENCH_SCRIPTS:-$here}
tmp=${BENCH_TMP:-$here/tmp}
server=${CALENDEX_PG_SERVER:-postgres://postgres@localhost:5432}
builds=${BENCH_BUILDS:-rails phoenix go}
scenarios=${BENCH_SCENARIOS:-slots booking race liveview_join}
latency=${BENCH_FAKE_LATENCY_MS:-50}
interval=${BENCH_SAMPLE_S:-1}
cooldown=${BENCH_COOLDOWN:-10}
day=$(date +%Y-%m-%d)

if [ "$smoke" = 1 ]; then
  runs=${runs:-1}
  out=${BENCH_OUT:-$here/results/smoke}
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

port_of() {
  case "$1" in
  rails) echo 3101 ;;
  phoenix) echo 3102 ;;
  go) echo 3103 ;;
  *) return 1 ;;
  esac
}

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

current=
# shellcheck disable=SC2329 # run by the EXIT trap
cleanup() {
  stop_sampler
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
  local stem=$out/$build/$name-$n status=0 before max mean
  before=$(mem_kib "$pid")
  : >"$stem.mem"
  start_sampler "$pid" "$stem.mem"
  if [ "$name" = race ]; then
    RACE_OUT=$stem "$sh/run-race.sh" "$build" 1 >"$stem.log" 2>&1 || status=$?
    [ ! -f "$stem-1.json" ] || mv "$stem-1.json" "$stem.json"
    [ ! -f "$stem-1.row.json" ] || mv "$stem-1.row.json" "$stem.row.json"
  else
    k6 run --quiet --summary-export "$stem.json" \
      -e "TARGET=http://localhost:$(port_of "$build")" -e "ROW_JSON=$stem.row.json" \
      "$here/$name.js" >"$stem.log" 2>&1 || status=$?
  fi
  stop_sampler
  # k6's --summary-export ends without a newline; the gate's final-newline
  # step refuses the published file otherwise.
  if [ -s "$stem.json" ] && [ -n "$(tail -c 1 "$stem.json")" ]; then echo >>"$stem.json"; fi
  read -r max mean < <(awk -v b="$before" '{ if ($1 > m) m = $1; s += $1; n++ } END { if (!n) { m = b; s = b; n = 1 } print m + 0, int(s / n) }' "$stem.mem")
  [ -f "$stem.row.json" ] || echo "{\"scenario\": \"$name\"}" >"$stem.row.json"
  jq --arg build "$build" --argjson n "$n" --argjson status "$status" \
    --argjson before "$before" --argjson max "$max" --argjson mean "$mean" \
    '. + {build: $build, run: $n, status: $status,
          error_pct: (if .error_rate == null then null else .error_rate * 100 end),
          mem_before_mib: ($before / 1024), mem_max_mib: ($max / 1024), mem_mean_mib: ($mean / 1024)}
     | if .scenario == "liveview_join" and (.joined // 0) > 0
       then . + {kib_per_booker: (($max - $before) / .joined)} else . end' \
    "$stem.row.json" >"$stem.row.tmp" && mv "$stem.row.tmp" "$stem.row.json"
  say "$build $name $n: $(grep -m1 -oE "(slots|booking|race|liveview_join) [0-9a-z]+=.*" "$stem.log" || echo 'no summary')"
  [ "$status" -eq 0 ] || fail "$build $name $n: exit $status (log ${stem#"$root"/}.log)"
}

forget_load_bookings() {
  psql -X -q -d "$server/calendex_bench_$1" -c "DELETE FROM bookings WHERE email LIKE 'load-%@example.com'" >/dev/null
}

if [ "$smoke" = 1 ]; then
  rm -rf "$out"
elif [ -e "$out" ]; then
  say "${out#"$root"/} exists; move it away or set BENCH_OUT"
  exit 1
fi
mkdir -p "$out"
say "mode $([ "$smoke" = 1 ] && echo smoke || echo full), $runs run(s) per scenario, builds: $builds, scenarios: $scenarios, into ${out#"$root"/}"
trap cleanup EXIT
"$sh/fake-google.sh" start "$latency"

for build in $builds; do
  mkdir -p "$out/$build"
  current=$build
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
      [ "$name" != booking ] || forget_load_bookings "$build"
      scenario "$build" "$name" "$n" "$pid"
      sleep "$cooldown"
    done
  done
  forget_load_bookings "$build"
  "$sh/stop.sh" "$build"
  current=
done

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
  echo "| power | $(pmset -g batt 2>/dev/null | head -n 1 | sed "s/^Now drawing from //; s/'//g" || echo unknown) |"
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

# shellcheck disable=SC2016 # a jq program: $s, $f are jq variables
summary_jq='
def med: sort | if length == 0 then null
  elif length % 2 == 1 then .[(length - 1) / 2]
  else (.[length / 2 - 1] + .[length / 2]) / 2 end;
def r: if . >= 100 then round else (. * 10 | round) / 10 end;
def cell($f): [.[] | .[$f] | select(. != null)]
  | if length == 0 then "-" else "\(med | r) (\(min | r)-\(max | r))" end;
def order: {"rails": 0, "phoenix": 1, "go": 2}[.] // 9;
def table($s; $title; $cols):
  [.[] | select(.scenario == $s)] as $rows
  | if ($rows | length) == 0 then empty else
      "## \($title)\n\n| build | runs | " + ($cols | map(.[0]) | join(" | ")) + " |\n|"
      + ("---|" * (($cols | length) + 2)) + "\n"
      + ([$rows | group_by(.build) | sort_by(.[0].build | order)[]
          | . as $g
          | "| \($g[0].build) | \($g | length) | "
            + ($cols | map(. as $c | $g | cell($c[1])) | join(" | ")) + " |"]
         | join("\n"))
      + "\n"
    end;
table("slots"; "Slot page (`slots.js`)";
  [["p50 ms", "p50"], ["p95 ms", "p95"], ["p99 ms", "p99"], ["max throughput /s", "throughput"],
   ["peak within budget /s", "peak"], ["errors %", "error_pct"], ["memory max MiB", "mem_max_mib"]]),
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

{
  echo "# Bench summary"
  echo
  if [ "$smoke" = 1 ]; then
    echo "SMOKE RUN of $day: tiny loads and durations to prove the pipeline"
    echo "(bench:T4); these numbers measure nothing and are not published."
  else
    echo "Run of $day (bench:T4, bench:V3)."
  fi
  echo
  echo "- machine: $(sysctl -n hw.model 2>/dev/null || uname -m), $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -p), $(sysctl -n hw.ncpu 2>/dev/null || nproc) cores, $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r): \`machine.md\`"
  echo "- versions: \`versions.md\`; server settings: \`config-<build>.md\` (root C8)"
  echo "- fake Google latency $latency ms (root V13); calendar connected (bench:T6)"
  echo "- $runs run(s) per scenario per build, one build running at a time (bench:C3)"
  echo "- p95 budget for peak throughput: ${P95_BUDGET_MS:-200} ms (bench:C5)"
  echo "- scenarios: $scenarios"
  ! picked slots || echo "- slot page rates: ${SLOTS_RATES:-25,50,100,200,400,800,1600}/s, ${SLOTS_STEP_S:-30} s each after ${SLOTS_WARMUP_S:-15} s uncounted warm-up at 20/s; latency at ${SLOTS_REF_RATE:-50}/s"
  ! picked booking || echo "- booking: ${BOOKING_RATE:-5}/s for ${BOOKING_DURATION_S:-30} s"
  ! picked liveview_join || echo "- LiveView: ${LV_VUS:-200} bookers"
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

say "summary in ${out#"$root"/}/summary.md"
exit "$failed"
