#!/usr/bin/env bash
# Contamination of a bench run, measured (bench:C6, bench:V3): who else
# used the machine's CPU while each run and slot step ran, and how many
# sockets to the fake Google sat in TIME_WAIT. bench/bench.sh runs
# `sample` for the whole bench and `report` after times.tsv.
#
#   sample <dir>  every CONTAM_SAMPLE_S (5) seconds until killed, appends
#                 to <dir>/contamination.log one row per process above
#                 1 % CPU, `ts|loadavg1|pid|ppid|pcpu|rss_kb|T<0|1>|command`
#                 (T1: in the bench's tree, below), and
#                 to <dir>/timewait.log one row `ts|loadavg1|time_wait`:
#                 TCP sockets in TIME_WAIT with an end on FAKE_GOOGLE_PORT
#                 (3110). timewait.log has a row every tick, so it also
#                 counts the ticks.
#   report <dir>  joins both logs on <dir>/times.tsv and prints one TSV row
#                 per run and per slot step: ticks in the window, mean
#                 load1, mean cores (pcpu / 100) of each class, the top
#                 foreign command, TIME_WAIT mean and max. A window no
#                 tick falls in gets `-`.
#
# The bench's tree, decided at sample time from every process, not only
# those above 1 %: CONTAM_BENCH_PID (bench.sh, so k6, its samplers and
# builds) and the pids in BENCH_TMP's *.pid files (the running server and
# the fake), their descendants, and the members of their process groups
# (bench/run.sh makes the server a group leader, so a worker its master
# left behind still counts). A k6 or Puma outside it is not this bench's:
# by name alone an orphan from an earlier run was billed as bench (B11).
#
# Classes, first match wins (bench/README.md):
#   bench    in the bench's tree (T1), or a shared service (postgres,
#            mailpit), or command holds CONTAM_ROOT (the worktree, default
#            this repo), or its parent in the same tick is bench. Rows
#            logged before B11 (no T field) keep the old rule: by name k6,
#            puma, solid-queue-* and footprint too
#   claude   the agent sessions (claude)
#   foreign  builds and tools outside the worktree: rustc, cargo, clang,
#            cc, ld, build scripts, nix and nix-* (B6), java, git, ruby,
#            node, go and its compile/link/asm, beam.smp, mix, bundle
#   desktop  the rest
# ps's pcpu is a decaying average: the figures are a guide, not an audit.
#
# usage: bench/contamination.sh sample|report <dir>
# Exit 0 on success, 1 when report lacks an input, 2 on usage.
set -euo pipefail

usage() {
  echo 'usage: bench/contamination.sh sample|report <dir>' >&2
  exit 2
}

[ "$#" -eq 2 ] || usage
action=$1
dir=$2
case "$action" in
sample | report) ;;
*) usage ;;
esac

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=${CONTAM_ROOT:-$(dirname "$here")}
tmp=${BENCH_TMP:-$here/tmp}
bench_pid=${CONTAM_BENCH_PID:-$PPID}
interval=${CONTAM_SAMPLE_S:-5}
port=${FAKE_GOOGLE_PORT:-3110}

say() { echo "contamination: $*" >&2; }

tick() {
  local now load
  now=${EPOCHREALTIME:-$(date +%s)}
  now=${now/,/.}
  load=$(sysctl -n vm.loadavg 2>/dev/null | awk '{ print $2 }' || true)
  load=${load:-0}
  local roots
  roots="$bench_pid $( (cat "$tmp"/*.pid 2>/dev/null || true) | tr "\n" " ")"
  { ps -A -o pid=,ppid=,pgid=,pcpu=,rss=,command= 2>/dev/null || true; } | awk -v t="$now" -v l="$load" -v roots="$roots" '
    BEGIN { n = split(roots, r, " "); for (i = 1; i <= n; i++) if (r[i] > 1) R[r[i]] = 1 }
    { k++; pid[k] = $1; up[$1] = $2; grp[$1] = $3; cpu[k] = $4; rss[k] = $5
      c = $0; sub(/^ *[0-9]+ +[0-9]+ +[0-9]+ +[0-9.]+ +[0-9]+ /, "", c); cmd[k] = c }
    function mine(p, d) {
      if (grp[p] in R) return 1
      for (d = 0; p != "" && p > 1 && d < 64; d++) { if (p in R) return 1; p = up[p] }
      return 0
    }
    END { for (i = 1; i <= k; i++) if (cpu[i] > 1)
      printf "%s|%s|%s|%s|%s|%s|T%d|%s\n", t, l, pid[i], up[pid[i]], cpu[i], rss[i], mine(pid[i]), cmd[i] }' \
    >>"$dir/contamination.log"
  { netstat -an -p tcp 2>/dev/null || true; } | awk -v t="$now" -v l="$load" -v port="$port" '
    $NF == "TIME_WAIT" && ($4 ~ ("[.:]" port "$") || $5 ~ ("[.:]" port "$")) { n++ } END { printf "%s|%s|%d\n", t, l, n }' >>"$dir/timewait.log"
}

if [ "$action" = sample ]; then
  mkdir -p "$dir"
  while :; do
    tick
    sleep "$interval"
  done
fi

for f in times.tsv timewait.log contamination.log; do
  [ -f "$dir/$f" ] || {
    say "no $f in $dir"
    exit 1
  }
done

# shellcheck disable=SC2016 # an awk program
awk -F'|' -v root="$root" '
  function name(c, w) { w = c; sub(/ .*/, "", w); sub(/.*\//, "", w); sub(/:$/, "", w); return w }
  function direct(c, tagged, mine, w) {
    w = name(c)
    if (mine || index(c, root) > 0 || w ~ /^(postgres|mailpit)$/) return "bench"
    if (w ~ /^(k6|puma|footprint|solid-queue.*)$/) return tagged ? "foreign" : "bench"
    if (w == "claude") return "claude"
    if (w ~ /^(rustc|cargo|clang|clang\+\+|cc|ld|ld64|build-script-.*|nix|nix-.*|java|git|git-.*|ruby|node|go|compile|link|asm|cgo|beam\.smp|mix|bundle)$/) return "foreign"
    return "desktop"
  }
  FILENAME ~ /timewait\.log$/ { n++; T[n] = $1; L[n] = $2; W[n] = $3; next }
  FILENAME ~ /contamination\.log$/ {
    r++; ts[r] = $1; pid[r] = $3; cores[r] = $5 / 100
    c = $0; sub(/^([^|]*\|){6}/, "", c); tagged = 0; mine = 0
    if (c ~ /^T[01]\|/) { tagged = 1; mine = (substr(c, 2, 1) == "1"); c = substr(c, 4) }
    cmd[r] = c; cls[r] = direct(c, tagged, mine); fname[r] = name(c)
    up[$1, $3] = $4; isb[$1, $3] = (cls[r] == "bench")
    next
  }
  FNR == 1 {
    # Children of a bench process in the same tick are bench (go build
    # under run.sh, a worker forked by puma).
    for (i = 1; i <= r; i++) {
      if (cls[i] == "bench") continue
      p = up[ts[i], pid[i]]
      for (d = 0; p != "" && p > 1 && d < 64; d++) { if (isb[ts[i], p]) { cls[i] = "bench"; break } p = up[ts[i], p] }
    }
    print "build\tscenario\trun\tstep_rate\tsamples\tload1\tbench\tforeign\tclaude\tdesktop\tforeign_top\ttime_wait_mean\ttime_wait_max"
    next
  }
  {
    a = $0; split(a, f, "\t"); from = f[5]; to = f[6]
    k = 0; ls = 0; ws = 0; wm = 0
    for (j = 1; j <= n; j++) if (T[j] >= from && T[j] <= to) { k++; ls += L[j]; ws += W[j]; if (W[j] + 0 > wm) wm = W[j] + 0 }
    if (k == 0) { printf "%s\t%s\t%s\t%s\t0\t-\t-\t-\t-\t-\t-\t-\t-\n", f[1], f[2], f[3], f[4]; next }
    delete S; delete F
    for (i = 1; i <= r; i++) if (ts[i] >= from && ts[i] <= to) { S[cls[i]] += cores[i]; if (cls[i] == "foreign") F[fname[i]] += cores[i] }
    top = "-"; tv = 0
    for (x in F) if (F[x] > tv) { tv = F[x]; top = sprintf("%s %.2f", x, F[x] / k) }
    printf "%s\t%s\t%s\t%s\t%d\t%.2f\t%.2f\t%.2f\t%.2f\t%.2f\t%s\t%.1f\t%d\n", f[1], f[2], f[3], f[4], k, ls / k,
      S["bench"] / k, S["foreign"] / k, S["claude"] / k, S["desktop"] / k, top, ws / k, wm
  }
' FS='|' "$dir/timewait.log" "$dir/contamination.log" FS='\t' "$dir/times.tsv"
