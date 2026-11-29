#!/usr/bin/env bash
# Timed runs of the four analytics engines (analytics §I, C5, V4): for
# each size, generate the data set if missing (analytics V3), load it
# into PostgreSQL, then run every engine ANALYTICS_RUNS times, measuring
# wall time, CPU and peak RSS, and check all answers are byte-equal.
# Meant for a quiet machine: one size at a time, nothing else running.
#
# usage: analytics/run.sh [1m|10m|100m ...]     default: 1m 10m
#
# env: ANALYTICS_RUNS (5), ANALYTICS_ENGINES ("sql go pyspark connect"),
#      ANALYTICS_OUT (analytics/results/<date>), ANALYTICS_STATE (data,
#      binary, server state; $CALENDEX_ROOT/.data/analytics),
#      ANALYTICS_DSN (postgresql://postgres@localhost:5432/calendex_analytics),
#      ANALYTICS_SAMPLE (sampling interval, s; 0.1).
#
# Writes to the out directory: times.tsv (size engine run wall_s cpu_s
# peak_rss_mib), summary.md (medians, min-max), answers/<size>.json,
# parity.txt, machine.txt. Exit 1 when any engine's answer differs.
#
# What each engine's numbers cover: go and pyspark = the command's
# process tree (pyspark's includes its JVM); connect = the Go client
# plus the Spark Connect server JVM; sql = the Python client plus every
# postgres process (CPU only: their RSS counts shared buffers once per
# process).
#
# Wall and CPU (analytics B5): the command runs under /usr/bin/time
# (ANALYTICS_TIME); wall is its real time (the sampling loop ended up to
# one sample late), CPU its user + sys, which covers it and every
# descendant it waited for, to the end; a descendant it never waited for (a JVM) counts by the last ps
# sample of its tree, whichever is more. The long-lived processes (the
# Connect server, postgres) count by a ps snapshot before and after.
# Sampling alone missed what ran after the last sample: a Go run shorter
# than one sample read 0.25 s for seconds of CPU.
#
# The Connect server's stop is trapped before it starts, so an interrupt
# while its JVM boots still stops it (analytics B4).
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=${CALENDEX_ROOT:-$(cd "$here/.." && pwd)}
state=${ANALYTICS_STATE:-$root/.data/analytics}
out=${ANALYTICS_OUT:-$here/results/$(date +%F)}
runs=${ANALYTICS_RUNS:-5}
engines=${ANALYTICS_ENGINES:-sql go pyspark connect}
dsn=${ANALYTICS_DSN:-postgresql://postgres@localhost:5432/calendex_analytics}
sample=${ANALYTICS_SAMPLE:-0.1}
timer=${ANALYTICS_TIME:-/usr/bin/time}
# Parquet ~70 B and PostgreSQL ~290 B per row (1M measured 2026-11-29),
# plus 2 GiB for Spark's scratch.
bytes_per_row=360
margin=$((2 * 1024 * 1024 * 1024))

usage() {
  echo 'usage: analytics/run.sh [1m|10m|100m ...]' >&2
  exit 2
}

rows_of() {
  case "$1" in
    1m) echo 1000000 ;;
    10m) echo 10000000 ;;
    100m) echo 100000000 ;;
    *) usage ;;
  esac
}

py() {
  (cd "$here/python" && python3 -m "calendex_analytics.$1" "${@:2}")
}

free_bytes() {
  df -Pk "$state" | awk 'NR == 2 { print $4 * 1024 }'
}

# prepare SIZE: the Parquet file and the PostgreSQL schema s<SIZE>.
prepare() {
  local size=$1 rows file need have
  rows=$(rows_of "$size")
  file=$state/bookings-$size.parquet
  if [ ! -f "$file" ] || ! grep -q "\"rows\": $rows," "${file%.parquet}.json" 2>/dev/null; then
    need=$((rows * bytes_per_row + margin))
    have=$(free_bytes)
    if [ "$have" -lt "$need" ]; then
      echo "run: $size needs ~$((need >> 30)) GiB free, $((have >> 30)) GiB left; skipped" >&2
      return 1
    fi
    echo "run: generating $size" >&2
    py generate synthetic --rows "$rows" "$file" >/dev/null
  fi
  if [ "$(psql -X -At -d "$dsn" -c "SELECT count(*) FROM s$size.bookings" 2>/dev/null)" != "$rows" ]; then
    echo "run: loading $size into PostgreSQL" >&2
    py load_pg --dsn "$dsn" --schema "s$size" "$file" >/dev/null
  fi
}

# One `ps` snapshot: summed RSS (KiB) and CPU (s) of the process trees
# rooted at the given pids, then the CPU of the first pid's tree alone.
# -S (BSD ps) adds each reaped child's CPU to its parent, so short-lived
# PostgreSQL parallel workers still count.
snapshot() {
  ps -S -A -o pid=,ppid=,rss=,time= | awk -v roots="$*" '
    function secs(t,  p, n) { n = split(t, p, ":"); return n == 3 ? p[1] * 3600 + p[2] * 60 + p[3] : p[1] * 60 + p[2] }
    { pid[NR] = $1; ppid[NR] = $2; rss[NR] = $3; cpu[NR] = secs($4) }
    END {
      n = split(roots, r, " "); for (i = 1; i <= n; i++) inside[r[i]] = 1
      first[r[1]] = 1
      do { grew = 0; for (i = 1; i <= NR; i++) if (!(pid[i] in inside) && (ppid[i] in inside)) { inside[pid[i]] = 1; grew = 1 } } while (grew)
      do { grew = 0; for (i = 1; i <= NR; i++) if (!(pid[i] in first) && (ppid[i] in first)) { first[pid[i]] = 1; grew = 1 } } while (grew)
      for (i = 1; i <= NR; i++) { if (pid[i] in inside) { kib += rss[i]; s += cpu[i] } if (pid[i] in first) f += cpu[i] }
      printf "%d %.2f %.2f\n", kib, s, f
    }'
}

# measure OUTFILE EXTRA_PIDS CMD...: run CMD (stdout to OUTFILE) in
# python/, under /usr/bin/time, and print "wall_s cpu_s peak_rss_mib" for
# CMD's tree plus EXTRA_PIDS' (analytics B5).
measure() {
  local outfile=$1 extra=$2 start end cpu0 cpu1 child kib tree peak=0 sampled=0 status=0 timed
  shift 2
  timed=$(mktemp)
  read -r _ cpu0 _ < <(snapshot "$extra")
  start=$EPOCHREALTIME
  # shellcheck disable=SC2016 # the inner bash expands $0 and $@
  "$timer" -p -o "$timed" bash -c 'cd "$0" && exec "$@"' "$here/python" "$@" >"$outfile" &
  child=$!
  while kill -0 "$child" 2>/dev/null; do
    read -r kib _ tree < <(snapshot "$child $extra")
    [ "$kib" -gt "$peak" ] && peak=$kib
    sampled=$tree
    sleep "$sample"
  done
  wait "$child" || status=$?
  end=$EPOCHREALTIME
  read -r _ cpu1 _ < <(snapshot "$extra")
  [ "$status" -eq 0 ] || {
    rm -f "$timed"
    return "$status"
  }
  awk -v s="$start" -v e="$end" -v c0="$cpu0" -v c1="$cpu1" -v t="$sampled" -v k="$peak" '
    $1 == "real" { real = $2 } $1 == "user" || $1 == "sys" { own += $2 }
    END { if (t > own) own = t; d = c1 > c0 ? c1 - c0 : 0; w = real != "" ? real : e - s; printf "%.3f\t%.2f\t%.0f\n", w, own + d, k / 1024 }' "$timed"
  rm -f "$timed"
}

postgres_pids() {
  pgrep -x postgres | tr '\n' ' '
}

# engine NAME SIZE: the command for one engine on one size, run in
# python/ (measure).
engine() {
  local file=$state/bookings-$2.parquet
  case "$1" in
    sql) echo "python3 -m calendex_analytics.engine_sql --dsn $dsn --schema s$2" ;;
    go) echo "$state/agg -engine parquet $file" ;;
    pyspark) echo "python3 -m calendex_analytics.engine_pyspark $file" ;;
    connect) echo "$state/agg -engine connect -remote $remote $file" ;;
    *)
      echo "run: unknown engine $1" >&2
      exit 2
      ;;
  esac
}

main() {
  local sizes=("$@") size name extra row ref status=0
  [ "${#sizes[@]}" -gt 0 ] || sizes=(1m 10m)
  for size in "${sizes[@]}"; do rows_of "$size" >/dev/null; done
  mkdir -p "$state" "$out/answers"
  export SPARK_SCRATCH=$state/spark
  (cd "$here/go" && go build -trimpath -o "$state/agg" ./cmd/agg)
  remote=
  if [[ " $engines " == *" connect "* ]]; then
    trap 'bash "$here/connect.sh" stop' EXIT
    trap 'exit 130' INT
    trap 'exit 143' TERM
    remote=$(bash "$here/connect.sh" start)
  fi
  printf 'size\tengine\trun\twall_s\tcpu_s\tpeak_rss_mib\n' >"$out/times.tsv"
  : >"$out/parity.txt"
  for size in "${sizes[@]}"; do
    prepare "$size" || continue
    ref=
    for name in $engines; do
      extra=
      [ "$name" = sql ] && extra=$(postgres_pids)
      [ "$name" = connect ] && extra=$(cat "$state"/connect/*SparkConnectServer-1.pid)
      for run in $(seq "$runs"); do
        # shellcheck disable=SC2046 # engine prints a command line
        row=$(measure "$out/answers/$size-$name.json" "$extra" $(engine "$name" "$size"))
        [ "$name" = sql ] && row=$(awk -F'\t' -v OFS='\t' '{ $3 = "-"; print }' <<<"$row")
        printf '%s\t%s\t%s\t%s\n' "$size" "$name" "$run" "$row" | tee -a "$out/times.tsv" >&2
      done
      if [ -z "$ref" ]; then
        ref=$out/answers/$size-$name.json
        mv "$ref" "$out/answers/$size.json"
        ref=$out/answers/$size.json
        echo "$size $name reference" >>"$out/parity.txt"
      elif cmp -s "$ref" "$out/answers/$size-$name.json"; then
        rm "$out/answers/$size-$name.json"
        echo "$size $name equal" >>"$out/parity.txt"
      else
        echo "$size $name DIFFERS (answers/$size-$name.json)" >>"$out/parity.txt"
        status=1
      fi
    done
  done
  summary >"$out/summary.md"
  machine >"$out/machine.txt"
  return "$status"
}

summary() {
  echo "# Analytics timings ($(date +%F), $runs runs each)"
  echo
  echo "median (min-max). Machine and versions: machine.txt. Parity: parity.txt."
  echo
  echo '| size | engine | wall s | CPU s | peak RSS MiB |'
  echo '|---|---|---|---|---|'
  awk -F'\t' 'NR > 1 { k = $1 "|" $2; n[k]++; w[k, n[k]] = $4; c[k, n[k]] = $5; m[k, n[k]] = $6; if (!(k in seen)) { seen[k] = 1; order[++o] = k } }
    function med(a, k, cnt,  i, j, t, v) {
      for (i = 1; i <= cnt; i++) v[i] = a[k, i]
      if (v[1] == "-") return "-"
      for (i = 1; i <= cnt; i++) for (j = i + 1; j <= cnt; j++) if (v[j] + 0 < v[i] + 0) { t = v[i]; v[i] = v[j]; v[j] = t }
      return v[int((cnt + 1) / 2)] " (" v[1] "-" v[cnt] ")"
    }
    END { for (i = 1; i <= o; i++) { k = order[i]; split(k, p, "|"); printf "| %s | %s | %s | %s | %s |\n", p[1], p[2], med(w, k, n[k]), med(c, k, n[k]), med(m, k, n[k]) } }' "$out/times.tsv"
}

machine() {
  echo "date: $(date -u +%FT%TZ)"
  echo "os: $(uname -srm)"
  sysctl -n machdep.cpu.brand_string hw.ncpu hw.memsize 2>/dev/null | paste -sd' ' - | sed 's/^/cpu, cores, memory bytes: /'
  echo "go: $(go version)"
  echo "python: $(python3 -c 'import sys, pyspark, pyarrow, numpy, psycopg; print(sys.version.split()[0], "pyspark", pyspark.__version__, "pyarrow", pyarrow.__version__, "numpy", numpy.__version__, "psycopg", psycopg.__version__)')"
  echo "java: $(java -version 2>&1 | head -n 1)"
  echo "postgres: $(psql -X -At -d "$dsn" -c 'SHOW server_version')"
  echo "spark: driver memory ${SPARK_DRIVER_MEMORY:-4g}, shuffle partitions ${SPARK_SHUFFLE_PARTITIONS:-16}, master local[*]"
  echo "sample interval: ${sample}s"
  for f in "$state"/bookings-*.json; do
    if [ -f "$f" ]; then echo "data $(basename "$f"): $(tr -d '\n ' <"$f")"; fi
  done
}

main "$@"
