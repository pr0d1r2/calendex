#!/usr/bin/env bats
# Mirror of scripts/effort.sh (root C11, scripts:T3, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../scripts/effort.sh"
  export EFFORT_FILE="$BATS_TEST_TMPDIR/effort.md" EFFORT_DATE=2026-12-02
  printf '| date | wave | build | node | tool calls | refusals | defects after green | wall time | notes |\n|---|---|---|---|---|---|---|---|---|\n' >"$EFFORT_FILE"
}

@test "a row lands at the end, in the table's column order" {
  run bash "$script" go wave-28 'booking (T5)' 40 1 0 '25 min' 'refusal: typos'
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$EFFORT_FILE")" = '| 2026-12-02 | wave-28 | go | booking (T5) | 40 | 1 | 0 | 25 min | refusal: typos |' ]
  [ "$(wc -l <"$EFFORT_FILE")" -eq 3 ]
}

@test "no notes give -, and a pipe in a field is escaped" {
  run bash "$script" - wave-1 'a|b' 1 0 0 '1 min'
  [ "$status" -eq 0 ]
  [ "$(tail -n 1 "$EFFORT_FILE")" = '| 2026-12-02 | wave-1 | - | a\|b | 1 | 0 | 0 | 1 min | - |' ]
}

@test "an unknown build, a count that is not a whole number or too few fields is usage" {
  run bash "$script" django wave-1 x 1 0 0 '1 min'
  [ "$status" -eq 2 ]
  run bash "$script" go wave-1 x many 0 0 '1 min'
  [ "$status" -eq 2 ]
  run bash "$script" go wave-1 x 1 0 0
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
  [ "$(wc -l <"$EFFORT_FILE")" -eq 2 ]
}

@test "a missing table is refused, not created" {
  rm "$EFFORT_FILE"
  run bash "$script" go wave-1 x 1 0 0 '1 min'
  [ "$status" -eq 2 ]
  [ ! -f "$EFFORT_FILE" ]
}
