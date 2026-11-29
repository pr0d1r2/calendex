#!/usr/bin/env bats
# Mirror of scripts/corpus-paths.sh (corpus:V1, corpus:V2, paradigm/V30).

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

# Symbols (corpus:V2): only a symbol written right beside a path is tied.
symbols() {
  printf 'package auth\nfunc (b *Booking) sync() {}\nfunc OwnerOnly() {}\n' >go/internal/auth/session.go
  printf 'module Auth\n  class MagicLinkJob\n    def cancel?; end\n  end\nend\n' >rails/app/a.rb
  printf 'defmodule Calendex.Booking.Record do\n  def move(a, b), do: {a, b}\nend\n' >rails/app/b.rb
}

@test "each spelling ties a symbol that its path still names" {
  symbols
  printf '%s\n' \
    '`go/internal/auth/session.go`, `(*Booking).sync` / `OwnerOnly`' \
    '`Auth::MagicLinkJob` in `rails/app/a.rb`' \
    'record `Calendex.Booking.Record` (`rails/app/b.rb`) and `Record.move/2` in `rails/app/*.rb`' \
    '| `rails/app/a.rb`, `Auth::MagicLinkJob#cancel?` | x |' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "a tied symbol its path no longer names is refused with file and line" {
  symbols
  printf '%s\n' 'ok' \
    '`go/internal/auth/session.go`, `(*Booking).sync` and `(*Booking).free`' \
    '`Auth::NoticeJob` in `rails/app/a.rb`' \
    '`Calendex.Booking.Commit` (`rails/app/b.rb`)' >page.md
  run bash "$script" page.md
  [ "$status" -eq 1 ]
  [ "${lines[0]}" = 'page.md:2: `(*Booking).free` is not in `go/internal/auth/session.go`' ]
  [ "${lines[1]}" = 'page.md:3: `Auth::NoticeJob` is not in `rails/app/a.rb`' ]
  [ "${lines[2]}" = 'page.md:4: `Calendex.Booking.Commit` is not in `rails/app/b.rb`' ]
  [ "${#lines[@]}" -eq 3 ]
}

@test "a symbol only near a path, or not a symbol shape, is not tied" {
  symbols
  printf '%s\n' \
    'Rails raises `NameError`; see `rails/app/a.rb`.' \
    'it raises `FunctionClauseError` (`rails/app/a.rb`, `cancel?`)' \
    '| `Calendex.Gone` | `rails/app/a.rb` |' \
    '`rails/app/a.rb`, `EXCLUDE USING gist` and `transaction { ... }`' \
    '```' '`Gone::Job` in `rails/app/a.rb`' '```' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
  [ "$output" = "" ]
}

@test "the exercises section may name symbols to write" {
  symbols
  printf '## Exercises\nadd `Auth::NewJob` in `rails/app/a.rb`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
}

@test "analytics is a node too: its paths and symbols are checked" {
  mkdir -p analytics/go/internal/parquetagg
  printf 'func merge(parts []*partial) *partial { return newPartial() }\n' >analytics/go/internal/parquetagg/agg.go
  printf 'see `analytics/go/internal/parquetagg/agg.go`, `newPartial`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 0 ]
  printf 'see `analytics/go/internal/parquetagg/agg.go`, `scanGroups`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 1 ]
  printf 'see `analytics/sql/q1_heatmap.sql`\n' >page.md
  run bash "$script" page.md
  [ "$status" -eq 1 ]
  [ "$output" = 'page.md:1: `analytics/sql/q1_heatmap.sql` does not exist' ]
}
