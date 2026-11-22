#!/usr/bin/env bats
# Mirror of bench/connect-calendar.sh (bench:T6, root V5, paradigm/V30). A
# fake k6 logs its arguments and exits $FAKE_STATUS, so no build runs.

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/connect-calendar.sh"
  js=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)/connect_calendar.js
  export CALLS="$BATS_TEST_TMPDIR/calls"
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\necho "$*" >>"$CALLS"\nexit "${FAKE_STATUS:-0}"\n' >"$BATS_TEST_TMPDIR/bin/k6"
  chmod +x "$BATS_TEST_TMPDIR/bin/k6"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  unset MAILPIT CALENDEX_OWNER_EMAIL
}

@test "no build is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "unknown build is refused with usage" {
  run bash "$script" django
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "two builds are refused with usage" {
  run bash "$script" rails go
  [ "$status" -eq 2 ]
}

@test "each build connects on its own port with the default Mailpit and owner" {
  for pair in rails:3101 phoenix:3102 go:3103 go-fiber:3104; do
    run bash "$script" "${pair%%:*}"
    [ "$status" -eq 0 ]
    grep -q "^run --quiet -e TARGET=http://localhost:${pair##*:} -e MAILPIT=http://localhost:8025 -e OWNER_EMAIL=owner@example.com $js\$" "$CALLS"
  done
}

@test "MAILPIT and CALENDEX_OWNER_EMAIL pass through" {
  MAILPIT=http://localhost:9025 CALENDEX_OWNER_EMAIL=me@example.com run bash "$script" go
  [ "$status" -eq 0 ]
  grep -q '\-e MAILPIT=http://localhost:9025 -e OWNER_EMAIL=me@example.com ' "$CALLS"
}

@test "a failed step fails the script with k6's status" {
  FAKE_STATUS=99 run bash "$script" phoenix
  [ "$status" -eq 99 ]
}
