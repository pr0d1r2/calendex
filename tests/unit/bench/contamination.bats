#!/usr/bin/env bats
# Mirror of bench/contamination.sh (bench:C6, bench:V3, paradigm/V30).
# ps, sysctl and netstat are stubs that print fixed machine states; the
# worktree path is CONTAM_ROOT, a made-up directory.

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/contamination.sh"
  export CONTAM_ROOT=/work/tree CONTAM_SAMPLE_S=0.1 FAKE_GOOGLE_PORT=3110
  export BENCH_TMP="$BATS_TEST_TMPDIR/tmp" CONTAM_BENCH_PID=300
  dir="$BATS_TEST_TMPDIR/out"
  mkdir -p "$dir" "$BATS_TEST_TMPDIR/bin" "$BENCH_TMP"
  # pid ppid pgid pcpu rss command. bench.sh is 300 (k6 204 under it); the
  # server, 201, leads group 201 (bench/run.sh); 202 is its worker, left
  # with ppid 1 by a master that died; 203 is a Puma worker from elsewhere.
  stub ps 'cat <<EOF
  101     1   101  50.0  2048 /work/tree/phoenix/_build/prod/rel/calendex/bin/beam.smp -- -root x
  102   101   101   0.5  1024 /work/tree/bench/tmp/calendex-go
  103     1   103  12.5  4096 /nix/store/abc-rustc/bin/rustc --crate-name foo
  104     1   104   3.0  8192 Finder | with a pipe
  201     1   201   0.5  1024 puma 7.1.0 (tcp://0.0.0.0:3101) [rails]
  202     1   201  40.0  1024 puma: cluster worker 0: 201 [rails]
  203     1   203  30.0  1024 puma: cluster worker 1: 77 [rails]
  204   300   300  20.0  1024 k6 run --quiet slots.js
  300     1   300   0.1  1024 bash bench/bench.sh
EOF'
  stub sysctl 'echo "{ 2.50 2.00 1.50 }"'
  stub netstat 'cat <<EOF
Active Internet connections (including servers)
Proto Recv-Q Send-Q  Local Address          Foreign Address        (state)
tcp4       0      0  127.0.0.1.50001        127.0.0.1.3110         TIME_WAIT
tcp4       0      0  127.0.0.1.3110         127.0.0.1.50002        TIME_WAIT
tcp4       0      0  127.0.0.1.50003        127.0.0.1.3110         ESTABLISHED
tcp4       0      0  127.0.0.1.50004        127.0.0.1.31100        TIME_WAIT
tcp4       0      0  127.0.0.1.50005        127.0.0.1.5432         TIME_WAIT
EOF'
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

stub() {
  printf '#!/usr/bin/env bash\n%s\n' "$2" >"$BATS_TEST_TMPDIR/bin/$1"
  chmod +x "$BATS_TEST_TMPDIR/bin/$1"
}

@test "no action, an unknown action or a missing directory is usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  run bash "$script" watch "$dir"
  [ "$status" -eq 2 ]
  run bash "$script" sample
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "sample logs every process above 1 % CPU and the TIME_WAIT sockets on the fake's port, each tick" {
  bash "$script" sample "$dir" &
  pid=$!
  # Two ticks at least, however slow the machine.
  for _ in $(seq 100); do [ "$(cat "$dir/timewait.log" 2>/dev/null | wc -l)" -lt 2 ] || break; sleep 0.1; done
  kill "$pid"
  wait "$pid" || true
  # ts|loadavg1|pid|ppid|pcpu|rss_kb|T<in tree>|command; 102 is under 1 %.
  grep -qE '^[0-9.]+\|2\.50\|101\|1\|50\.0\|2048\|T0\|/work/tree/phoenix/_build/prod/rel/calendex/bin/beam\.smp -- -root x$' "$dir/contamination.log"
  grep -qE '^[0-9.]+\|2\.50\|104\|1\|3\.0\|8192\|T0\|Finder \| with a pipe$' "$dir/contamination.log"
  ! grep -q '|102|' "$dir/contamination.log"
  # ts|loadavg1|time_wait: both ends of :3110, not ESTABLISHED, not :31100.
  [ "$(wc -l <"$dir/timewait.log")" -ge 2 ]
  [ "$(cut -d'|' -f2,3 "$dir/timewait.log" | sort -u)" = "2.50|2" ]
}

@test "report: mean cores per class over each run and slot step, TIME_WAIT mean and max" {
  printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s\n' >"$dir/times.tsv"
  printf 'go\tslots\t1\t-\t100\t130\n' >>"$dir/times.tsv"
  printf 'go\tslots\t1\t25\t100\t110\n' >>"$dir/times.tsv"
  printf 'go\tslots\t1\t50\t120\t130\n' >>"$dir/times.tsv"
  printf 'go\tbooking\t1\t-\t200\t210\n' >>"$dir/times.tsv"
  # Ticks at 100, 105, 110, 120, 125, 130.
  for t in 100 105 110; do echo "$t|1.00|10" >>"$dir/timewait.log"; done
  for t in 120 125 130; do echo "$t|3.00|40" >>"$dir/timewait.log"; done
  {
    # bench: worktree path, k6, postgres and puma by name, a child of a
    # bench process (go build under bench/run.sh).
    echo '100|1.00|11|1|100.0|1|/work/tree/bench/tmp/calendex-go'
    echo '100|1.00|12|1|50.0|1|k6 run --quiet slots.js'
    echo '100|1.00|13|1|30.0|1|postgres: postgres calendex_bench_go [local] idle'
    echo '100|1.00|14|1|20.0|1|puma: cluster worker 0: 9 [rails]'
    echo '100|1.00|15|11|40.0|1|/nix/store/x-go/bin/go build -o y'
    # foreign: a build outside the worktree; git inside the worktree is bench.
    echo '100|1.00|21|1|150.0|1|/nix/store/r/bin/rustc --crate-name z'
    echo '100|1.00|22|1|60.0|1|git -C /work/tree status'
    # claude and desktop.
    echo '100|1.00|31|1|30.0|1|claude --resume'
    echo '100|1.00|41|1|90.0|1|/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder'
    echo '120|3.00|21|1|300.0|1|/nix/store/r/bin/rustc --crate-name z'
    echo '125|3.00|23|1|60.0|1|git fetch origin'
  } >"$dir/contamination.log"
  run bash "$script" report "$dir"
  [ "$status" -eq 0 ]
  [ "${lines[0]}" = "$(printf 'build\tscenario\trun\tstep_rate\tsamples\tload1\tbench\tforeign\tclaude\tdesktop\tforeign_top\ttime_wait_mean\ttime_wait_max')" ]
  # Whole run: 6 ticks. bench 3.0 / 6, foreign (1.5 + 3 + 0.6) / 6.
  [ "${lines[1]}" = "$(printf 'go\tslots\t1\t-\t6\t2.00\t0.50\t0.85\t0.05\t0.15\trustc 0.75\t25.0\t40')" ]
  # 25/s: 3 ticks; git -C /work/tree counts as bench.
  [ "${lines[2]}" = "$(printf 'go\tslots\t1\t25\t3\t1.00\t1.00\t0.50\t0.10\t0.30\trustc 0.50\t10.0\t10')" ]
  [ "${lines[3]}" = "$(printf 'go\tslots\t1\t50\t3\t3.00\t0.00\t1.20\t0.00\t0.00\trustc 1.00\t40.0\t40')" ]
  # A window no tick falls in: no figures, not zeros.
  [ "${lines[4]}" = "$(printf 'go\tbooking\t1\t-\t0\t-\t-\t-\t-\t-\t-\t-\t-')" ]
}

@test "sample marks the bench's tree: under bench.sh, or in the server's process group, not by name (B11)" {
  echo 201 >"$BENCH_TMP/rails.pid"
  bash "$script" sample "$dir" &
  pid=$!
  for _ in $(seq 100); do [ -s "$dir/timewait.log" ] && break; sleep 0.1; done
  kill "$pid"
  wait "$pid" || true
  # the worker its master left, still in the server's group
  grep -qE '^[0-9.]+\|2\.50\|202\|1\|40\.0\|1024\|T1\|puma: cluster worker 0' "$dir/contamination.log"
  # k6, a child of bench.sh
  grep -qE '\|204\|300\|20\.0\|1024\|T1\|k6 run' "$dir/contamination.log"
  # a Puma worker of no tree of this bench
  grep -qE '\|203\|1\|30\.0\|1024\|T0\|puma: cluster worker 1' "$dir/contamination.log"
}

@test "report: in the tree is bench; k6 or puma outside it is foreign; untagged old rows keep the name rule (B11)" {
  printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s\n' >"$dir/times.tsv"
  printf 'rails\tslots\t1\t-\t100\t100\n' >>"$dir/times.tsv"
  echo '100|1.00|0' >"$dir/timewait.log"
  {
    echo '100|1.00|202|1|40.0|1|T1|puma: cluster worker 0: 201 [rails]'
    echo '100|1.00|203|1|30.0|1|T0|puma: cluster worker 1: 77 [rails]'
    echo '100|1.00|205|1|20.0|1|T0|postgres: postgres calendex_bench_rails [local] idle'
    echo '100|1.00|206|1|10.0|1|k6 run --quiet slots.js'
  } >"$dir/contamination.log"
  run bash "$script" report "$dir"
  [ "$status" -eq 0 ]
  # bench: tree 0.4 + postgres 0.2 + untagged k6 0.1; foreign: orphan puma 0.3.
  [ "${lines[1]}" = "$(printf 'rails\tslots\t1\t-\t1\t1.00\t0.70\t0.30\t0.00\t0.00\tpuma 0.30\t0.0\t0')" ]
}

@test "report: nix tools by any name are foreign (B6)" {
  printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s\n' >"$dir/times.tsv"
  printf 'phoenix\tslots\t2\t-\t100\t100\n' >>"$dir/times.tsv"
  echo '100|1.00|0' >"$dir/timewait.log"
  echo '100|1.00|51|1|70.0|1|/nix/store/n/bin/nix-collect-garbage --delete-older-than 30d' >"$dir/contamination.log"
  run bash "$script" report "$dir"
  [ "$status" -eq 0 ]
  [ "${lines[1]}" = "$(printf 'phoenix\tslots\t2\t-\t1\t1.00\t0.00\t0.70\t0.00\t0.00\tnix-collect-garbage 0.70\t0.0\t0')" ]
}

@test "report without times.tsv or the sampler's logs fails and says which" {
  run bash "$script" report "$dir"
  [ "$status" -eq 1 ]
  [[ "$output" == *times.tsv* ]]
  printf 'build\tscenario\trun\tstep_rate\tstart_epoch_s\tend_epoch_s\n' >"$dir/times.tsv"
  run bash "$script" report "$dir"
  [ "$status" -eq 1 ]
  [[ "$output" == *timewait.log* ]]
}
