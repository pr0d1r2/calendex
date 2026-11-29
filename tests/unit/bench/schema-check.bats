#!/usr/bin/env bats
# Mirror of bench/schema-check.sh (bench:T2, root V12, paradigm/V30).

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/schema-check.sh"
  bench=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)
  root=$(dirname "$bench")
  export SCHEMA_CHECK_DIR="$BATS_TEST_TMPDIR/out"
  export CALLS="$BATS_TEST_TMPDIR/calls"
  export SHAPES="$BATS_TEST_TMPDIR/shapes"
  mkdir -p "$BATS_TEST_TMPDIR/bin" "$SHAPES"
  : >"$CALLS"
  # Migration tools log their call; a STUB_FAIL_<tool> makes one fail.
  for tool in dropdb createdb bundle mix goose; do
    printf '#!/usr/bin/env bash\necho "%s $* DATABASE_URL=${DATABASE_URL:-} SCHEMA=${SCHEMA:-} CALENDEX_DATABASE=${CALENDEX_DATABASE:-}" >>"$CALLS"\nexit "${STUB_FAIL_%s:-0}"\n' \
      "$tool" "$tool" >"$BATS_TEST_TMPDIR/bin/$tool"
  done
  # psql prints the shape stored for the database named by -d.
  printf '#!/usr/bin/env bash\nwhile [ "$#" -gt 0 ]; do [ "$1" = -d ] && db=${2##*/}; shift; done\ncat "$SHAPES/$db.txt"\n' \
    >"$BATS_TEST_TMPDIR/bin/psql"
  chmod +x "$BATS_TEST_TMPDIR/bin"/*
  PATH="$BATS_TEST_TMPDIR/bin:$PATH"
  for b in rails phoenix go; do
    printf 'table bookings persistence=p\ncolumn bookings.start_at timestamp(6) without time zone null=NO\n' \
      >"$SHAPES/calendex_bench_schema_$b.txt"
  done
}

@test "equal shapes pass" {
  run bash "$script"
  [ "$status" -eq 0 ]
  [[ "$output" == *"rails phoenix go: product tables equal (root V12)"* ]]
}

@test "a differing build fails and prints the diff" {
  printf 'table bookings persistence=p\ncolumn bookings.start_at timestamp without time zone null=NO\n' \
    >"$SHAPES/calendex_bench_schema_phoenix.txt"
  run bash "$script"
  [ "$status" -eq 1 ]
  [[ "$output" == *"-column bookings.start_at timestamp(6) without time zone null=NO"* ]]
  [[ "$output" == *"+column bookings.start_at timestamp without time zone null=NO"* ]]
  [[ "$output" == *"phoenix product tables differ from rails's (root V12)"* ]]
  [[ "$output" == *"go product tables equal rails's"* ]]
}

@test "each build migrates a fresh scratch database with its own command" {
  run bash "$script"
  [ "$status" -eq 0 ]
  grep -q '^dropdb --if-exists --force -h localhost -U postgres calendex_bench_schema_rails ' "$CALLS"
  grep -q '^createdb -h localhost -U postgres calendex_bench_schema_go ' "$CALLS"
  grep -q "^bundle exec rails db:migrate DATABASE_URL=postgres://postgres@localhost:5432/calendex_bench_schema_rails SCHEMA=$SCHEMA_CHECK_DIR/rails-schema.rb " "$CALLS"
  grep -q '^mix ecto.migrate --quiet .*CALENDEX_DATABASE=calendex_bench_schema_phoenix$' "$CALLS"
  grep -q "^goose -dir $root/go/db/migrations postgres postgres://postgres@localhost:5432/calendex_bench_schema_go up " "$CALLS"
}

@test "the first named build is the reference" {
  run bash "$script" go phoenix
  [ "$status" -eq 0 ]
  [[ "$output" == *"phoenix product tables equal go's"* ]]
  ! grep -q '^bundle' "$CALLS"
}

@test "a failed migration stops with status 2" {
  STUB_FAIL_goose=1 run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == *"go migration failed"* ]]
}

@test "one build alone is refused with usage: it compares with nothing (bench B12)" {
  run bash "$script" go
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
  [ ! -s "$CALLS" ]
}

@test "unknown build is refused with usage" {
  run bash "$script" rails django
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "the shape query exempts job-queue and version tables" {
  run grep -c 'exempt' "$bench/schema-shape.sql"
  [ "$output" -ge 1 ]
  run grep -F 'solid_queue_|oban_|river_)|^(schema_migrations|ar_internal_metadata|goose_db_version)' "$script"
  [ "$status" -eq 0 ]
}
