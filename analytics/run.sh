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
# plus the Spark Connect server JVM; sql = psql plus every postgres
# process (CPU only: their RSS counts shared buffers once per process).
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=${CALENDEX_ROOT:-$(cd "$here/.." && pwd)}
state=${ANALYTICS_STATE:-$root/.data/analytics}
out=${ANALYTICS_OUT:-$here/results/$(date +%F)}
runs=${ANALYTICS_RUNS:-5}
engines=${ANALYTICS_ENGINES:-sql go pyspark connect}
dsn=${ANALYTICS_DSN:-postgresql://postgres@localhost:5432/calendex_analytics}
sample=${ANALYTICS_SAMPLE:-0.1}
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
# rooted at the given pids. -S (BSD ps) adds each reaped child's CPU to
# its parent, so short-lived PostgreSQL parallel workers still count.
snapshot() {
  ps -S -A -o pid=,ppid=,rss=,time= | awk -v roots="$*" '
    function secs(t,  p, n) { n = split(t, p, ":"); return n == 3 ? p[1] * 3600 + p[2] * 60 + p[3] : p[1] * 60 + p[2] }
    { pid[NR] = $1; ppid[NR] = $2; rss[NR] = $3; cpu[NR] = secs($4) }
    END {
      n = split(roots, r, " "); for (i = 1; i <= n; i++) inside[r[i]] = 1
      do { grew = 0; for (i = 1; i <= NR; i++) if (!(pid[i] in inside) && (ppid[i] in inside)) { inside[pid[i]] = 1; grew = 1 } } while (grew)
      for (i = 1; i <= NR; i++) if (pid[i] in inside) { kib += rss[i]; s += cpu[i] }
      printf "%d %.2f\n", kib, s
    }'
}

# measure OUTFILE EXTRA_PIDS CMD...: run CMD (stdout to OUTFILE) and
# print "wall_s cpu_s peak_rss_mib" for CMD's tree plus EXTRA_PIDS'.
measure() {
  local outfile=$1 extra=$2 start end cpu0 child kib cpu peak=0 last=0 status=0
  shift 2
  read -r _ cpu0 < <(snapshot "$extra")
  start=$EPOCHREALTIME
  "$@" >"$outfile" &
  child=$!
  while kill -0 "$child" 2>/dev/null; do
    read -r kib cpu < <(snapshot "$child $extra")
    [ "$kib" -gt "$peak" ] && peak=$kib
    last=$cpu
    sleep "$sample"
  done
  wait "$child" || status=$?
  end=$EPOCHREALTIME
  [ "$status" -eq 0 ] || return "$status"
  awk -v s="$start" -v e="$end" -v c0="$cpu0" -v c="$last" -v k="$peak" \
    'BEGIN { printf "%.3f\t%.2f\t%.0f\n", e - s, (c > c0 ? c - c0 : 0), k / 1024 }'
}

postgres_pids() {
  pgrep -x postgres | tr '\n' ' '
}

# engine NAME SIZE: the command for one engine on one size.
engine() {
  local file=$state/bookings-$2.parquet
  case "$1" in
    sql) echo "psql_engine $2" ;;
    go) echo "$state/agg -engine parquet $file" ;;
    pyspark) echo "py engine_pyspark $file" ;;
    connect) echo "$state/agg -engine connect -remote $remote $file" ;;
    *)
      echo "run: unknown engine $1" >&2
      exit 2
      ;;
  esac
}

psql_engine() {
  py engine_sql --dsn "$dsn" --schema "s$1"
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
    remote=$(bash "$here/connect.sh" start)
    trap 'bash "$here/connect.sh" stop' EXIT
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
