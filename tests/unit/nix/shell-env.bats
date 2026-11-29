#!/usr/bin/env bats
# Mirror of nix/shell-env.sh (nix C2, nix B3, paradigm/V30): sourced from
# a subdirectory of a scratch checkout and of a linked worktree.

setup() {
  env_sh=$(cd "$BATS_TEST_DIRNAME/../../../nix" && pwd)/shell-env.sh
  repo="$BATS_TEST_TMPDIR/repo"
  git init -q "$repo"
  git -C "$repo" -c user.email=t@example.com -c user.name=t commit -q --allow-empty -m init
  mkdir -p "$repo/analytics/go"
  unset CALENDEX_WORKER
}

@test "from a subdirectory every path hangs off the top level, and no .data/ appears there (nix B3)" {
  cd "$repo/analytics/go"
  . "$env_sh"
  [ "$CALENDEX_ROOT" = "$(cd "$repo" && pwd -P)" ] || [ "$CALENDEX_ROOT" = "$repo" ]
  [ "$GOPATH" = "$CALENDEX_ROOT/.data/go" ]
  [ "$PGHOST" = "$CALENDEX_ROOT/.data" ]
  [ "$GOLANGCI_LINT_CACHE" = "$CALENDEX_ROOT/.data/golangci-lint" ]
  [ -z "${CALENDEX_WORKER:-}" ]
  [ ! -e "$repo/analytics/go/.data" ]
}

@test "a linked worktree gets its database suffix, from a subdirectory too (nix B1)" {
  git -C "$repo" worktree add -q "$BATS_TEST_TMPDIR/wave-7.x" 2>/dev/null
  mkdir -p "$BATS_TEST_TMPDIR/wave-7.x/go"
  cd "$BATS_TEST_TMPDIR/wave-7.x/go"
  . "$env_sh"
  [ "$CALENDEX_WORKER" = _wave_7_x_ ]
  [ "$GOPATH" = "$CALENDEX_ROOT/.data/go" ]
  [ "$(basename "$CALENDEX_ROOT")" = wave-7.x ]
}

@test "outside a git checkout the current directory stands in" {
  mkdir -p "$BATS_TEST_TMPDIR/plain"
  cd "$BATS_TEST_TMPDIR/plain"
  GIT_CEILING_DIRECTORIES=$BATS_TEST_TMPDIR . "$env_sh"
  [ "$CALENDEX_ROOT" = "$PWD" ]
}
