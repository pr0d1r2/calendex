#!/usr/bin/env bats
# Mirror of scripts/corpus-paths.sh (corpus:V1, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../scripts/corpus-paths.sh"
  cd "$BATS_TEST_TMPDIR"
  mkdir -p go/internal/auth rails/app
  touch go/internal/auth/session.go rails/app/a.rb rails/app/b.rb
}

@test "existing paths and matching globs pass" {
  printf 'see `go/internal/auth/session.go` and `rails/app/*.rb`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "a missing path is refused with file and line" {
  printf 'ok\nsee `go/internal/auth/gone.go`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 1 ]
  [ "$output" = 'page.md:2: `go/internal/auth/gone.go` does not exist' ]
}

@test "a glob matching nothing is refused" {
  printf 'see `rails/app/*.erb`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 1 ]
  [ "$output" = 'page.md:1: `rails/app/*.erb` does not exist' ]
}

@test "paths outside the nodes are ignored" {
  printf 'see `golang.org/x/tools/go/analysis` and `config/routes.rb`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
}

@test "the exercises section may name files to create" {
  printf 'see `rails/app/a.rb`\n## Exercises\nadd `go/internal/auth/new.go`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
}
