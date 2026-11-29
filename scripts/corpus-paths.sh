#!/usr/bin/env bash
# Corpus citation check (corpus:V1, corpus:V2): every repository path a
# corpus page cites in backticks must exist, and every code symbol cited
# as living in such a path must still be named in it, so a rename or a
# deletion in any build cannot leave the study set pointing at nothing.
#
# usage: scripts/corpus-paths.sh FILE...
#
# Paths (V1): only paths under a top-level node count (rails/, phoenix/,
# go/, fixtures/, bench/, scripts/, nix/, corpus/, analytics/). A path with * must
# match at least one file.
#
# Symbols (V2): only a symbol written right beside a path is tied to it,
# in one of three spellings (C2's "path + symbol"):
#   `PATH`, `SYM`            further `SYM`s may follow, joined by ", ",
#                            " / ", " and " or ", and "
#   `SYM` in `PATH`
#   `SYM` (`PATH`)           the parentheses hold the path alone
# A path merely mentioned in the same cell or sentence ties nothing, nor
# does "`SYM` (`PATH`, `fn`)": that names fn, not SYM. The
# symbol must appear, as a whole word, in the path (a directory or a glob
# is searched through). Only its last name is looked for:
# `Auth::MagicLinkJob` -> MagicLinkJob, `Booking#cancel` -> cancel,
# `Calendex.Booking.Record` -> Record, `Bookings.cancel/2` -> cancel,
# `(*Booking).sync` -> sync. A SYM is one of these shapes and nothing
# else, so prose and code fragments in backticks are never read as one:
#   Ruby     A::B[::C][#m|.m]  and  A#m
#   Elixir   A.B[.C]  and  [A.]f/arity
#   Go       (*T).m  and  (T).m
#   names    CamelCase (OwnerOnly) and camelCase (lockDays)
# Lines inside ``` fences are not read for symbols.
#
# The "## Exercises" section and everything after it is skipped:
# exercises name files a learner is asked to create.
set -euo pipefail
shopt -s nullglob

# A cited path is inline code: backticks around a path under a node.
node='(rails|phoenix|go|fixtures|bench|scripts|nix|corpus|analytics)/[A-Za-z0-9_./*-]+'
# shellcheck disable=SC2016
cited="\`$node\`"

const='[A-Z][A-Za-z0-9_]*'
meth='[a-z_][A-Za-z0-9_]*[?!]?'
id='[A-Za-z_][A-Za-z0-9_]*'
shapes=(
  "^$const(::$const)+([#.]$meth)?\$"
  "^$const#$meth\$"
  "^$const(\\.$const)+\$"
  "^($const\\.)*$meth/[0-9]+\$"
  "^\\(\\*?$id\\)\\.$id\$"
  '^[A-Z][a-z0-9]+([A-Z][a-z0-9]*)+$'
  '^[a-z][a-z0-9]*([A-Z][a-z0-9]*)+$'
)

# The three spellings that tie symbols to a path (header).
sep='(, | / | and |, and )'
# shellcheck disable=SC2016
ties=(
  "$cited, \`[^\`]+\`($sep\`[^\`]+\`)*"
  "\`[^\`]+\` in $cited"
  "\`[^\`]+\` \\($cited\\)"
)

symbol() {
  local s
  for s in "${shapes[@]}"; do
    [[ $1 =~ $s ]] && return 0
  done
  return 1
}

# The name a symbol's file must hold: its last segment, arity dropped.
leaf() {
  local s=${1%/*}
  s=${s##*::}
  s=${s##*#}
  s=${s##*.}
  echo "$s"
}

# One tie: its backticked items, the one path among them, its symbols.
check_tie() {
  local file=$1 n=$2 tie=$3 item path='' name
  local -a items=() syms=() files
  # shellcheck disable=SC2016
  while read -r item; do
    [ -n "$item" ] && items+=("$item")
  done < <(grep -oE '`[^`]+`' <<<"$tie" | tr -d '`')
  for item in "${items[@]}"; do
    if [ -z "$path" ] && [[ $item =~ ^$node$ ]]; then
      path=$item
    elif symbol "$item"; then
      syms+=("$item")
    fi
  done
  [ -n "$path" ] && [ ${#syms[@]} -gt 0 ] || return 0
  # Word splitting is the point here: it expands the glob.
  # shellcheck disable=SC2206
  files=($path)
  [ ${#files[@]} -gt 0 ] && [ -e "${files[0]}" ] || return 0 # V1 reports it
  for item in "${syms[@]}"; do
    name=$(leaf "$item")
    if ! grep -rqFw -- "$name" "${files[@]}"; then
      echo "$file:$n: \`$item\` is not in \`$path\`"
      status=1
    fi
  done
}

status=0
# check_tie only names the page in its message; nothing writes the page.
# shellcheck disable=SC2094
for file in "$@"; do
  n=0
  fence=0
  while IFS= read -r line || [ -n "$line" ]; do
    n=$((n + 1))
    [[ $line == '## Exercises'* ]] && break
    if [[ $line =~ ^[[:space:]]*\`\`\` ]]; then
      fence=$((1 - fence))
      continue
    fi
    while read -r path; do
      [ -n "$path" ] || continue
      # shellcheck disable=SC2206
      matches=($path)
      if [ ${#matches[@]} -eq 0 ] || [ ! -e "${matches[0]}" ]; then
        echo "$file:$n: \`$path\` does not exist"
        status=1
      fi
    done < <(grep -oE "$cited" <<<"$line" | tr -d '`')
    [ "$fence" = 0 ] && [[ $line =~ $cited ]] || continue
    for tie in "${ties[@]}"; do
      while IFS= read -r match; do
        [ -n "$match" ] && check_tie "$file" "$n" "$match"
      done < <(grep -oE "$tie" <<<"$line" || true)
    done
  done <"$file"
done
exit "$status"
