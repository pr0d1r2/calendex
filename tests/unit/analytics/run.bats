#!/usr/bin/env bats
# Mirror of analytics/run.sh (analytics:T4, paradigm/V30). Stubs for go,
# python3, psql and df stand in for the toolchain and the database; the
# measuring (ps, timing) is real.

setup() {
  script="$BATS_TEST_DIRNAME/../../../analytics/run.sh"
  export ANALYTICS_STATE="$BATS_TEST_TMPDIR/state"
  export ANALYTICS_OUT="$BATS_TEST_TMPDIR/out"
  export ANALYTICS_RUNS=2
  export ANALYTICS_ENGINES="go pyspark"
  export ANALYTICS_SAMPLE=0.05
  export CALLS="$BATS_TEST_TMPDIR/calls"
  export ANSWER='{"q1_heatmap": [[1,10,1]]}'
  export PYSPARK_ANSWER=$ANSWER
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  : >"$CALLS"
  bin=$BATS_TEST_TMPDIR/bin
  # go build writes an agg that prints $ANSWER; go version prints a line.
  cat >"$bin/go" <<'STUB'
#!/usr/bin/env bash
echo "go $*" >>"$CALLS"
if [ "$1" = build ]; then
  while [ "$1" != -o ]; do shift; done
  # AGG_BURN=n: n loop turns of CPU before the answer (analytics B5).
  printf '#!/usr/bin/env bash\ni=0; while [ "$i" -lt "${AGG_BURN:-0}" ]; do i=$((i + 1)); done\necho "$ANSWER"\n' >"$2"
  chmod +x "$2"
else
  echo "go version stub"
fi
STUB
  # python3 -m: generate writes the file and its manifest; load_pg and
  # engines log or print; python3 -c prints a version line.
  cat >"$bin/python3" <<'STUB'
#!/usr/bin/env bash
[ "$1" = -c ] && { echo "python stub"; exit 0; }
echo "python3 $*" >>"$CALLS"
case "$2" in
  calendex_analytics.generate)
    file=${*: -1}
    echo parquet >"$file"
    printf '{\n  "rows": %s,\n  "seed": 25\n}\n' "$5" >"${file%.parquet}.json"
    ;;
  calendex_analytics.engine_pyspark) echo "$PYSPARK_ANSWER" ;;
esac
STUB
  # psql: count(*) answers $PG_COUNT (none = no table), SHOW a version.
  cat >"$bin/psql" <<'STUB'
#!/usr/bin/env bash
case "$*" in
  *count*) [ -n "${PG_COUNT:-}" ] && echo "$PG_COUNT" || exit 1 ;;
  *SHOW*) echo 18.1 ;;
esac
STUB
  cat >"$bin/df" <<'STUB'
#!/usr/bin/env bash
printf 'Filesystem 1024-blocks Used Available Capacity Mounted\n/dev/x 1 1 %s 1%% /\n' "${DF_FREE_KIB:-1073741824}"
STUB
  chmod +x "$bin"/*
  PATH="$bin:$PATH"
}

@test "an unknown size is refused with usage" {
  run bash "$script" 2m
  [ "$status" -eq 2 ]
  [[ "$output" == *usage:* ]]
}

@test "a run generates and loads the data, times each engine and checks parity" {
  run bash "$script" 1m
  [ "$status" -eq 0 ]
  grep -q 'calendex_analytics.generate synthetic --rows 1000000 .*/state/bookings-1m.parquet' "$CALLS"
  grep -q 'calendex_analytics.load_pg --dsn postgresql://postgres@localhost:5432/calendex_analytics --schema s1m ' "$CALLS"
  [ "$(head -n 1 "$ANALYTICS_OUT/times.tsv")" = "$(printf 'size\tengine\trun\twall_s\tcpu_s\tpeak_rss_mib')" ]
  [ "$(grep -c $'^1m\tgo\t' "$ANALYTICS_OUT/times.tsv")" -eq 2 ]
  [ "$(grep -c $'^1m\tpyspark\t' "$ANALYTICS_OUT/times.tsv")" -eq 2 ]
  grep -qE $'^1m\tgo\t1\t[0-9]+\\.[0-9]{3}\t[0-9]+\\.[0-9]{2}\t[0-9]+$' "$ANALYTICS_OUT/times.tsv"
  [ "$(cat "$ANALYTICS_OUT/answers/1m.json")" = "$ANSWER" ]
  grep -qx '1m go reference' "$ANALYTICS_OUT/parity.txt"
  grep -qx '1m pyspark equal' "$ANALYTICS_OUT/parity.txt"
  [ ! -f "$ANALYTICS_OUT/answers/1m-pyspark.json" ]
  grep -qE '^\| 1m \| go \| [0-9.]+ \([0-9.]+-[0-9.]+\) \|' "$ANALYTICS_OUT/summary.md"
  grep -q '^postgres: 18.1$' "$ANALYTICS_OUT/machine.txt"
}

@test "an engine whose answer differs fails the run and keeps its answer" {
  export PYSPARK_ANSWER='{"q1_heatmap": [[1,10,2]]}'
  run bash "$script" 1m
  [ "$status" -eq 1 ]
  grep -qx '1m pyspark DIFFERS (answers/1m-pyspark.json)' "$ANALYTICS_OUT/parity.txt"
  [ "$(cat "$ANALYTICS_OUT/answers/1m-pyspark.json")" = "$PYSPARK_ANSWER" ]
}

@test "data already made and loaded is reused" {
  mkdir -p "$ANALYTICS_STATE"
  echo parquet >"$ANALYTICS_STATE/bookings-1m.parquet"
  printf '{\n  "rows": 1000000,\n  "seed": 25\n}\n' >"$ANALYTICS_STATE/bookings-1m.json"
  export PG_COUNT=1000000
  run bash "$script" 1m
  [ "$status" -eq 0 ]
  ! grep -q 'calendex_analytics.generate' "$CALLS"
  ! grep -q 'calendex_analytics.load_pg' "$CALLS"
}

@test "a size the disk cannot hold is skipped" {
  export DF_FREE_KIB=1024
  run bash "$script" 100m
  [ "$status" -eq 0 ]
  [[ "$output" == *"100m needs ~"*"GiB free"*"skipped"* ]]
  ! grep -q 'calendex_analytics.generate' "$CALLS"
  [ "$(wc -l <"$ANALYTICS_OUT/times.tsv")" -eq 1 ]
}

@test "sql reports no RSS: PostgreSQL's shared buffers would count per process" {
  export ANALYTICS_ENGINES=sql ANALYTICS_RUNS=1
  cat >"$BATS_TEST_TMPDIR/bin/python3" <<'STUB'
#!/usr/bin/env bash
[ "$1" = -c ] && { echo "python stub"; exit 0; }
case "$2" in
  calendex_analytics.engine_sql) echo "$ANSWER" ;;
esac
STUB
  export PG_COUNT=1000000
  mkdir -p "$ANALYTICS_STATE"
  echo parquet >"$ANALYTICS_STATE/bookings-1m.parquet"
  printf '"rows": 1000000,\n' >"$ANALYTICS_STATE/bookings-1m.json"
  run bash "$script" 1m
  [ "$status" -eq 0 ]
  grep -qE $'^1m\tsql\t1\t[0-9.]+\t[0-9.]+\t-$' "$ANALYTICS_OUT/times.tsv"
  grep -q '^| 1m | sql | .* | - |$' "$ANALYTICS_OUT/summary.md"
}

@test "CPU counts the whole run, after the last sample too (analytics B5)" {
  # One sample at the start at most: the run burns its CPU after it.
  AGG_BURN=400000 ANALYTICS_ENGINES=go ANALYTICS_RUNS=1 ANALYTICS_SAMPLE=5 run bash "$script" 1m
  [ "$status" -eq 0 ]
  cpu=$(awk -F'\t' '$2 == "go" { print $5 }' "$ANALYTICS_OUT/times.tsv")
  wall=$(awk -F'\t' '$2 == "go" { print $4 }' "$ANALYTICS_OUT/times.tsv")
  # Nearly all of a busy loop's wall time is CPU; a last-sample reading
  # gave 0 here.
  awk -v c="$cpu" -v w="$wall" 'BEGIN { exit !(c >= 0.5 * w && c > 0.1) }'
}

@test "each engine runs under /usr/bin/time, in python/, and its user + sys is the CPU (analytics B5)" {
  stub_time="$BATS_TEST_TMPDIR/bin/fake-time"
  cat >"$stub_time" <<'STUB'
#!/usr/bin/env bash
echo "time $*" >>"$CALLS"
out=$3
shift 3
"$@"
s=$?
printf 'real 1.00\nuser 2.50\nsys 0.50\n' >"$out"
exit "$s"
STUB
  chmod +x "$stub_time"
  ANALYTICS_TIME=$stub_time ANALYTICS_RUNS=1 run bash "$script" 1m
  [ "$status" -eq 0 ]
  grep -q '^time -p -o .* bash -c cd "$0" && exec "$@" .*/analytics/python .*/state/agg -engine parquet ' "$CALLS"
  grep -q '^time -p -o .* python3 -m calendex_analytics.engine_pyspark ' "$CALLS"
  [ "$(awk -F'\t' '$2 == "go" { print $5 }' "$ANALYTICS_OUT/times.tsv")" = 3.00 ]
}
