#!/usr/bin/env bats
# Mirror of bench/run-race.sh (bench:T3, bench:V2, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/run-race.sh"
  race=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)/race.js
  calls="$BATS_TEST_TMPDIR/calls"
  # A fake k6: logs its arguments; a race run prints what $FAKE_RACE holds
  # and exits $FAKE_STATUS; a cancel run exits $FAKE_CANCEL_STATUS.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  cat >"$BATS_TEST_TMPDIR/bin/k6" <<'EOF'
#!/usr/bin/env bash
echo "$*" >>"$CALLS"
case "$*" in
*CANCEL=*) echo 'cancel ok'; exit "${FAKE_CANCEL_STATUS:-0}" ;;
esac
printf '%b' "${FAKE_RACE:-}"
exit "${FAKE_STATUS:-0}"
EOF
  chmod +x "$BATS_TEST_TMPDIR/bin/k6"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  export CALLS="$calls"
  export FAKE_RACE='time="t" level=info msg="winner=/b/tok-1" source=console\nrace 303=1 409=49 other=0\n'
}

@test "rails races on port 3101, 5 runs by default" {
  run bash "$script" rails
  [ "$status" -eq 0 ]
  [ "$(grep -c "^run --quiet -e TARGET=http://localhost:3101 $race$" "$calls")" -eq 5 ]
  [ "$(grep -c '^run [0-9]: race 303=1 409=49 other=0$' <<<"$output")" -eq 5 ]
}

@test "phoenix races on port 3102" {
  run bash "$script" phoenix 1
  [ "$status" -eq 0 ]
  grep -q "^run --quiet -e TARGET=http://localhost:3102 $race$" "$calls"
}

@test "go races on port 3103" {
  run bash "$script" go 1
  [ "$status" -eq 0 ]
  grep -q "^run --quiet -e TARGET=http://localhost:3103 $race$" "$calls"
}

@test "go-fiber races on port 3104" {
  run bash "$script" go-fiber 1
  [ "$status" -eq 0 ]
  grep -q "^run --quiet -e TARGET=http://localhost:3104 $race$" "$calls"
}

@test "the winner is cancelled after each run" {
  run bash "$script" rails 2
  [ "$status" -eq 0 ]
  [ "$(grep -c "^run --quiet -e TARGET=http://localhost:3101 -e CANCEL=/b/tok-1 $race$" "$calls")" -eq 2 ]
  [ "$(sed -n 2p "$calls")" = "run --quiet -e TARGET=http://localhost:3101 -e CANCEL=/b/tok-1 $race" ]
}

@test "a run without a winner cancels nothing" {
  export FAKE_RACE='race 303=0 409=50 other=0\n'
  export FAKE_STATUS=99
  run bash "$script" rails 1
  [ "$status" -eq 1 ]
  ! grep -q CANCEL "$calls"
}

@test "a failed run fails the script and counts unexpected statuses" {
  export FAKE_RACE='msg="winner=/b/tok-1"\nmsg="unexpected=500"\nmsg="unexpected=500"\nrace 303=1 409=47 other=2\n'
  export FAKE_STATUS=99
  run bash "$script" rails 2
  [ "$status" -eq 1 ]
  [[ "$output" == *"run 1: race 303=1 409=47 other=2"* ]]
  [[ "$output" == *"2 unexpected=500"* ]]
  [ "$(grep -c '^run --quiet -e TARGET=http://localhost:3101 /' "$calls")" -eq 2 ]
}

@test "RACE_OUT keeps each run's k6 summary and row beside the stem" {
  RACE_OUT="$BATS_TEST_TMPDIR/out/race" run bash "$script" go 2
  [ "$status" -eq 0 ]
  stem="$BATS_TEST_TMPDIR/out/race"
  grep -q "^run --quiet --summary-export $stem-1.json -e ROW_JSON=$stem-1.row.json -e TARGET=http://localhost:3103 $race$" "$calls"
  grep -q "^run --quiet --summary-export $stem-2.json -e ROW_JSON=$stem-2.row.json -e TARGET=http://localhost:3103 $race$" "$calls"
  ! grep -q "CANCEL=.*summary-export\|summary-export.*CANCEL=" "$calls"
}

@test "a failed cancel fails the script" {
  export FAKE_CANCEL_STATUS=99
  run bash "$script" rails 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"cancel of /b/tok-1 failed"* ]]
}

@test "a run without a summary says so" {
  export FAKE_RACE='boom\n'
  export FAKE_STATUS=107
  run bash "$script" rails 1
  [ "$status" -eq 1 ]
  [[ "$output" == *"run 1: race no summary"* ]]
}

@test "unknown build is refused with usage" {
  run bash "$script" django
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "no build is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "a run count that is not a positive integer is refused with usage" {
  run bash "$script" rails 0
  [ "$status" -eq 2 ]
  run bash "$script" rails five
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "too many arguments are refused with usage" {
  run bash "$script" rails 2 3
  [ "$status" -eq 2 ]
}
