#!/usr/bin/env bash
# Root V12 check: every build migrates its own database from empty to the
# same product-table shape. Migrates each build with its own migration
# command into a scratch database `calendex_bench_schema_<build>`, reads
# the product tables from the catalog (tables, columns with type,
# nullability, default and identity; check, exclusion, primary, unique and
# foreign-key constraints; indexes), and diffs each build against rails.
# Job-queue and migration-version tables are exempt (root V12).
#
# usage: bench/schema-check.sh [build...]    (default: rails phoenix go)
#
# Two builds at least: one alone compares with nothing, and passed
# silently (bench B12).
#
# Exit 0 when every build's shape equals rails', 1 on any difference (each
# printed as a unified diff), 2 on a usage or migration error.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
server=${CALENDEX_PG_SERVER:-postgres://postgres@localhost:5432}
out=${SCHEMA_CHECK_DIR:-$here/tmp/schema-check}

usage() {
  echo 'usage: bench/schema-check.sh [rails|phoenix|go...] (two or more)' >&2
  exit 2
}

builds=("$@")
[ "${#builds[@]}" -gt 0 ] || builds=(rails phoenix go)
for b in "${builds[@]}"; do
  case "$b" in rails | phoenix | go) ;; *) usage ;; esac
done
[ "${#builds[@]}" -ge 2 ] || usage

# Tables no product node owns: the job queues and migration bookkeeping.
exempt="^(solid_queue_|oban_|river_)|^(schema_migrations|ar_internal_metadata|goose_db_version)\$"

migrate() {
  local build=$1 db=$2 url="$server/$2"
  dropdb --if-exists --force -h localhost -U postgres "$db"
  createdb -h localhost -U postgres "$db"
  case "$build" in
  rails)
    # SCHEMA names a file that does not exist, so db:migrate runs every
    # migration instead of loading db/schema.rb (rails B2).
    (cd "$root/rails" && DATABASE_URL="$url" SCHEMA="$out/rails-schema.rb" \
      SKIP_TEST_DATABASE=true bundle exec rails db:migrate)
    ;;
  phoenix)
    (cd "$root/phoenix" && CALENDEX_DATABASE="$db" mix ecto.migrate --quiet)
    ;;
  go)
    goose -dir "$root/go/db/migrations" postgres "$url" up
    ;;
  esac
}

# One sorted line per fact (bench/schema-shape.sql); OIDs and positions
# never appear, so two databases of the same shape print the same bytes.
shape() {
  psql -X -At -v ON_ERROR_STOP=1 -v exempt="$exempt" -d "$server/$1" -f "$here/schema-shape.sql"
}

mkdir -p "$out"
for b in "${builds[@]}"; do
  echo "schema-check: migrating $b into calendex_bench_schema_$b" >&2
  migrate "$b" "calendex_bench_schema_$b" >"$out/$b-migrate.log" 2>&1 || {
    echo "schema-check: $b migration failed; see $out/$b-migrate.log" >&2
    exit 2
  }
  shape "calendex_bench_schema_$b" >"$out/$b.txt"
done

reference=${builds[0]}
status=0
for b in "${builds[@]:1}"; do
  if diff -u --label "$reference" --label "$b" "$out/$reference.txt" "$out/$b.txt"; then
    echo "schema-check: $b product tables equal $reference's" >&2
  else
    echo "schema-check: $b product tables differ from $reference's (root V12)" >&2
    status=1
  fi
done
[ "$status" -eq 0 ] && echo "schema-check: ${builds[*]}: product tables equal (root V12)" >&2
exit "$status"
