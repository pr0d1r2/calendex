#!/usr/bin/env bats
# Mirror of scripts/commit-msg.sh and .githooks/commit-msg (root V14,
# scripts:V1, scripts B4, paradigm/V30): a scratch repository whose hooks
# path is this repo's .githooks, so a real `git commit` runs the hook.

setup() {
  repo=$(cd "$BATS_TEST_DIRNAME/../../.." && pwd)
  script="$repo/scripts/commit-msg.sh"
  cd "$BATS_TEST_TMPDIR"
  git init -q work
  cd work
  git config user.email t@example.com
  git config user.name t
  mkdir scripts
  cp "$repo/scripts/names.sh" "$repo/scripts/commit-msg.sh" scripts/
  git config core.hooksPath "$repo/.githooks"
  printf 'secret-host.example\n' >"$BATS_TEST_TMPDIR/deny"
  : >"$BATS_TEST_TMPDIR/allow"
  export NAMES_DENYLIST="$BATS_TEST_TMPDIR/deny" NAMES_ALLOWLIST="$BATS_TEST_TMPDIR/allow"
  unset CI
  # The pre-commit hook runs hk on the scratch repo; a stub hk passes, so
  # only the commit-msg hook decides here.
  mkdir -p "$BATS_TEST_TMPDIR/bin"
  printf '#!/usr/bin/env bash\nexit 0\n' >"$BATS_TEST_TMPDIR/bin/hk"
  chmod +x "$BATS_TEST_TMPDIR/bin/hk"
  export PATH="$BATS_TEST_TMPDIR/bin:$PATH"
}

@test "a clean message and clean paths pass" {
  printf 'x\n' >a.txt
  git add a.txt
  printf 'Add a\n' >msg
  run bash "$script" msg
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "a private name in the message is refused by entry number" {
  printf 'x\n' >a.txt
  git add a.txt
  printf 'Add a\n\nfor Secret-Host.example\n' >msg
  run bash "$script" msg
  [ "$status" -eq 1 ]
  [ "$output" = "commit-message:3: private name (denylist entry 1)" ]
}

@test "a private name in a staged path is refused, its contents clean" {
  mkdir -p docs
  printf 'x\n' >docs/secret-host.example.md
  git add docs
  printf 'Add notes\n' >msg
  run bash "$script" msg
  [ "$status" -eq 1 ]
  [ "$output" = "staged-paths:1: private name (denylist entry 1)" ]
}

@test "a rename away from a private path still names the old path" {
  printf 'x\n' >secret-host.example
  git add secret-host.example
  git -c core.hooksPath=/dev/null commit -q -m init
  git mv secret-host.example plain
  printf 'Rename\n' >msg
  run bash "$script" msg
  [ "$status" -eq 1 ]
  [[ "$output" == "staged-paths:"*"private name"* ]]
}

@test "no message file is usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  run bash "$script" missing
  [ "$status" -eq 2 ]
}

@test "git commit runs the hook: a private name in the message stops the commit" {
  printf 'x\n' >a.txt
  git add a.txt
  run git commit -q -m 'Add a for secret-host.example'
  [ "$status" -ne 0 ]
  [[ "$output" == *"private name (denylist entry 1)"* ]]
  run git rev-parse -q --verify HEAD
  [ "$status" -ne 0 ]
  run git commit -q -m 'Add a'
  [ "$status" -eq 0 ]
}
