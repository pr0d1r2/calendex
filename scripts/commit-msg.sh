#!/usr/bin/env bash
# Name guard for what the pre-commit step cannot see (root V14, scripts:V1,
# scripts B4): the commit message and the staged paths. hk's `names` step
# reads staged file contents only, so a private name in a message or in a
# file's path went through. Run by .githooks/commit-msg (core.hooksPath,
# set by the dev shell) on git's message file.
#
# usage: scripts/commit-msg.sh MSGFILE
#
# The staged path list goes to a temporary file named `staged-paths` that
# scripts/names.sh reads like any other, so a hit says `staged-paths:<n>`:
# line n of `git diff --cached --name-only`. Exit as names.sh: 0 clean,
# 1 refused; 2 on usage.
set -euo pipefail

[ "$#" -eq 1 ] && [ -f "$1" ] || {
  echo 'usage: scripts/commit-msg.sh MSGFILE' >&2
  exit 2
}

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
dir=$(mktemp -d)
trap 'rm -rf "$dir"' EXIT
# Renames give both sides (--no-renames): the old path leaves the tree, the
# new one enters it, and both are named in the commit.
git diff --cached --name-only --no-renames >"$dir/staged-paths"
cp "$1" "$dir/commit-message"
# names.sh runs in the repository (it finds the denylist from there); its
# messages name the two files without the temporary directory.
status=0
bash "$here/names.sh" "$dir/commit-message" "$dir/staged-paths" >"$dir/out" 2>&1 || status=$?
sed "s|^$dir/||" "$dir/out"
exit "$status"
