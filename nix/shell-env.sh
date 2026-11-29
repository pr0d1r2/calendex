#!/usr/bin/env bash
# The dev shell's environment (nix C2), sourced by flake.nix's shellHook:
# every tool and cache stays inside the checkout, never global gems, hex
# archives or the Go module cache.
#
# Paths hang off the checkout's top level, not $PWD: `nix develop` from a
# subdirectory made a stray .data/ there (analytics/go/.data held a Go
# module cache the gate's gofmt then walked; nix B3). Outside a git
# checkout, the current directory stands in.
#
# usage: . nix/shell-env.sh   (sets and exports; prints nothing)

CALENDEX_ROOT=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
export CALENDEX_ROOT
export PGDATA="$CALENDEX_ROOT/.data/postgres"
export PGHOST="$CALENDEX_ROOT/.data"
export BUNDLE_PATH="$CALENDEX_ROOT/.data/bundle"
export GEM_HOME="$CALENDEX_ROOT/.data/gems"
export MIX_HOME="$CALENDEX_ROOT/.data/mix"
export HEX_HOME="$CALENDEX_ROOT/.data/hex"
export GOPATH="$CALENDEX_ROOT/.data/go"
export GOFLAGS="-modcacherw"
export CARGO_HOME="$CALENDEX_ROOT/.data/cargo"
# elixir_make NIF downloads (lazy_html) default to ~/Library/Caches (phoenix report).
export ELIXIR_MAKE_CACHE_DIR="$CALENDEX_ROOT/.data/elixir_make"
# golangci-lint caches by package path in ~/Library/Caches, shared by
# every worktree: one worktree's results leaked into another (nix B2).
export GOLANGCI_LINT_CACHE="$CALENDEX_ROOT/.data/golangci-lint"
export RUFF_CACHE_DIR="$CALENDEX_ROOT/.data/ruff"
export PYTHONPYCACHEPREFIX="$CALENDEX_ROOT/.data/pycache"
# A linked worktree is a wave worker: it shares the main checkout's
# PostgreSQL, so its test databases carry its own suffix (B1).
if [ "$(git rev-parse --path-format=absolute --git-dir 2>/dev/null)" != "$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" ]; then
  CALENDEX_WORKER="_$(basename "$CALENDEX_ROOT" | tr -c 'a-z0-9_' '_' | cut -c1-24)"
  export CALENDEX_WORKER
fi
