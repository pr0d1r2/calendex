#!/usr/bin/env bash
# Corpus link check (corpus:V1): every repository path a corpus page cites
# in backticks must exist, so a rename or a deletion in any build cannot
# leave the study set pointing at nothing.
#
# usage: scripts/corpus-paths.sh FILE...
#
# Only paths under a top-level node count (rails/, phoenix/, go/, fixtures/,
# bench/, scripts/, nix/, corpus/). A path with * must match at least one
# file. The "## Exercises" section and everything after it is skipped:
# exercises name files a learner is asked to create.
set -euo pipefail
shopt -s nullglob

# A cited path is inline code: backticks around a path under a node.
# shellcheck disable=SC2016
cited='`(rails|phoenix|go|fixtures|bench|scripts|nix|corpus)/[A-Za-z0-9_./*-]+`'

status=0
for file in "$@"; do
  n=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [[ $line == '## Exercises'* ]] && break
    while read -r path; do
      [ -n "$path" ] || continue
      # Word splitting is the point here: it expands the glob.
      # shellcheck disable=SC2206
      matches=($path)
      if [ ${#matches[@]} -eq 0 ] || [ ! -e "${matches[0]}" ]; then
        echo "$file:$n: \`$path\` does not exist"
        status=1
      fi
    done < <(grep -oE "$cited" <<<"$line" | tr -d '`')
  done <"$file"
done
exit "$status"
