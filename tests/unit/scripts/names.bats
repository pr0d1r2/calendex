#!/usr/bin/env bats
# Mirror of scripts/names.sh (scripts:V1, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../scripts/names.sh"
  cd "$BATS_TEST_TMPDIR"
  git init -q .
  printf 'secret-host.example\n' >deny
  printf 'owner/public|2026-11-07\n' >allow
  export NAMES_DENYLIST="$BATS_TEST_TMPDIR/deny"
  export NAMES_ALLOWLIST="$BATS_TEST_TMPDIR/allow"
  unset CI
  # Built at runtime, so this file holds no literal repository link.
  gh=github.com
}

@test "clean file passes" {
  printf 'nothing to see\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "private name is refused by entry number, name not printed" {
  printf 'ok\nssh to Secret-Host.example now\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 1 ]
  [ "$output" = "f.md:2: private name (denylist entry 1)" ]
}

@test "unlisted repository is refused" {
  printf 'see https://%s/owner/hidden\n' "$gh" >f.md
  run bash "$script" f.md
  [ "$status" -eq 1 ]
  [ "$output" = 'f.md:1: repository `owner/hidden` is not in scripts/public-repos.txt' ]
}

@test "listed repository passes, flake form too" {
  printf '%s/owner/public and %s:owner/public\n' "$gh" github >f.nix
  run bash "$script" f.nix
  [ "$status" -eq 0 ]
}

@test "missing denylist refuses outside CI" {
  rm deny
  printf 'x\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 1 ]
  [[ "$output" == *"private names were not checked"* ]]
}

@test "in CI without denylist the allowlist half still runs" {
  rm deny
  printf '%s/owner/hidden\n' "$gh" >f.md
  CI=1 run bash "$script" f.md
  [ "$status" -eq 1 ]
  [[ "$output" == *"owner/hidden"* ]]
}

@test "allowlist row without a date is refused" {
  printf 'owner/public\n' >allow
  printf 'x\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 1 ]
  [[ "$output" == *"has no public date"* ]]
}

@test "flake.lock owner and repo fields are checked" {
  printf '{\n  "locked": {\n    "owner": "owner",\n    "repo": "public",\n    "type": "github"\n  },\n  "original": {\n    "owner": "owner",\n    "repo": "hidden"\n  }\n}\n' >flake.lock
  run bash "$script" flake.lock
  [ "$status" -eq 1 ]
  [ "$output" = 'flake.lock:9: repository `owner/hidden` is not in scripts/public-repos.txt' ]
}

@test "linked worktree reads the main checkout's denylist" {
  unset NAMES_DENYLIST
  mkdir -p .private
  printf 'secret-host.example\n' >.private/denylist
  git -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
  git worktree add -q wt
  cd wt
  printf 'Secret-Host.example\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 1 ]
  [ "$output" = "f.md:1: private name (denylist entry 1)" ]
}

@test "repository name with a dot is read whole, trailing dot is not" {
  printf 'owner/public.io|2026-11-25\n' >>allow
  printf 'see %s/owner/public.io and %s/owner/public.\n' "$gh" "$gh" >f.md
  run bash "$script" f.md
  [ "$status" -eq 0 ]
  printf 'see %s/owner/public.io-x\n' "$gh" >g.md
  run bash "$script" g.md
  [ "$status" -eq 1 ]
  [ "$output" = 'g.md:1: repository `owner/public.io-x` is not in scripts/public-repos.txt' ]
}

@test "re: entry matches a whole word only" {
  printf 're:(^|[^a-z0-9])acme([^a-z0-9]|$)\n' >deny
  printf 'webkitAcmeSelector stays\n' >f.md
  run bash "$script" f.md
  [ "$status" -eq 0 ]
  printf 'ask Acme today\n' >g.md
  run bash "$script" g.md
  [ "$status" -eq 1 ]
  [ "$output" = "g.md:1: private name (denylist entry 1)" ]
}
