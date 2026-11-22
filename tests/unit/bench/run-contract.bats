#!/usr/bin/env bats
# Mirror of bench/run-contract.sh (bench:T1, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/run-contract.sh"
  suite=$(cd "$BATS_TEST_DIRNAME/../../../bench/contract" && pwd)/contract.js
  # A fake k6 that prints its arguments, so no build has to run.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\necho "$*"\n' >"$BATS_TEST_TMPDIR/bin/k6"
  chmod +x "$BATS_TEST_TMPDIR/bin/k6"
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "rails runs the suite on port 3101" {
  run bash "$script" rails
  [ "$status" -eq 0 ]
  [ "$output" = "run -e TARGET=http://localhost:3101 $suite" ]
}

@test "phoenix runs the suite on port 3102" {
  run bash "$script" phoenix
  [ "$status" -eq 0 ]
  [ "$output" = "run -e TARGET=http://localhost:3102 $suite" ]
}

@test "go runs the suite on port 3103" {
  run bash "$script" go
  [ "$status" -eq 0 ]
  [ "$output" = "run -e TARGET=http://localhost:3103 $suite" ]
}

@test "go-fiber runs the suite on port 3104" {
  run bash "$script" go-fiber
  [ "$status" -eq 0 ]
  [ "$output" = "run -e TARGET=http://localhost:3104 $suite" ]
}

@test "extra arguments go to k6 before the suite" {
  run bash "$script" go --quiet -e MAILPIT=http://localhost:18025
  [ "$status" -eq 0 ]
  [ "$output" = "run -e TARGET=http://localhost:3103 --quiet -e MAILPIT=http://localhost:18025 $suite" ]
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

@test "k6 exit status passes through" {
  printf '#!/usr/bin/env bash\nexit 99\n' >"$BATS_TEST_TMPDIR/bin/k6"
  run bash "$script" rails
  [ "$status" -eq 99 ]
}
