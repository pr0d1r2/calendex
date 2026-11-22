#!/usr/bin/env bash
# Name guard (root V14, scripts:C2, paradigm/V37): refuses committed text that
# holds a private name from the local .private/denylist, or that links a
# repository missing from scripts/public-repos.txt, including the owner and
# repo fields of flake.lock.
#
# usage: scripts/names.sh FILE...
#
# A denylist hit is reported by entry number only, so the guard never prints
# the name it protects, and that line reports nothing else. The denylist is
# never committed: without it the guard refuses, except in CI (CI set), where
# only the allowlist half runs.
set -euo pipefail
shopt -s nocasematch

root=$(git rev-parse --show-toplevel)
# A linked worktree has no .private/ of its own: read the main checkout's,
# found through the shared git dir (B2).
main=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")
deny=${NAMES_DENYLIST:-$root/.private/denylist}
[ -f "$deny" ] || [ -n "${NAMES_DENYLIST:-}" ] || deny=$main/.private/denylist
allow=${NAMES_ALLOWLIST:-$root/scripts/public-repos.txt}

if [ ! -f "$deny" ] && [ -z "${CI:-}" ]; then
  echo "names: $deny is missing, so private names were not checked" >&2
  exit 1
fi

entries=()
if [ -f "$deny" ]; then
  while IFS= read -r line || [ -n "$line" ]; do
    case $line in '' | '#'*) continue ;; esac
    entries+=("$line")
  done <"$deny"
fi

allowed=()
while IFS='|' read -r repo date || [ -n "$repo" ]; do
  case $repo in '' | '#'*) continue ;; esac
  [[ $date =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ ]] || {
    echo "names: $allow: row \`$repo\` has no public date" >&2
    exit 1
  }
  allowed+=("$repo")
done <"$allow"

# Repo names may hold dots (crates.io-index), so the name part allows them;
# a trailing dot is sentence punctuation, not part of the name (B3).
repo_re='github(\.com/|:)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]*[A-Za-z0-9_-])'
owner_re='"owner": *"([A-Za-z0-9_.-]+)"'
lock_re='"repo": *"([A-Za-z0-9_.-]+)"'
status=0

# listed FILE LINE REPO: report REPO unless the allowlist holds it.
listed() {
  local a
  for a in ${allowed[@]+"${allowed[@]}"}; do [ "$a" = "$3" ] && return 0; done
  echo "$1:$2: repository \`$3\` is not in scripts/public-repos.txt"
  status=1
}

# The loop reads "$file"; listed only names it in a message (SC2094 is a
# false positive here).
# shellcheck disable=SC2094
for file in "$@"; do
  [ -f "$file" ] || continue
  n=0
  owner=""
  while IFS= read -r text || [ -n "$text" ]; do
    n=$((n + 1))
    hit=0
    for i in ${entries[@]+"${!entries[@]}"}; do
      entry=${entries[$i]}
      # A `re:` entry is an extended regex, so a name can be matched as a
      # whole word (one matched inside an htmx API name); the rest match as
      # plain substrings. nocasematch applies to both.
      if [[ $entry == re:* ]]; then
        [[ $text =~ ${entry#re:} ]] || continue
      else
        [[ $text == *"$entry"* ]] || continue
      fi
      echo "$file:$n: private name (denylist entry $((i + 1)))"
      hit=1
      status=1
      break
    done
    [ "$hit" -eq 1 ] && continue
    rest=$text
    while [[ $rest =~ $repo_re ]]; do
      rest=${rest#*"${BASH_REMATCH[0]}"}
      listed "$file" "$n" "${BASH_REMATCH[2]}"
    done
    # flake.lock form: "owner" then "repo" on later lines of one node.
    if [[ $text =~ $owner_re ]]; then
      owner=${BASH_REMATCH[1]}
    elif [[ $text =~ $lock_re ]] && [ -n "$owner" ]; then
      listed "$file" "$n" "$owner/${BASH_REMATCH[1]}"
    fi
  done <"$file"
done
exit "$status"
