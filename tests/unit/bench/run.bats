#!/usr/bin/env bats
# Mirror of bench/run.sh (bench:T2, root C8, paradigm/V30). Every tool the
# script calls is a stub that logs its call; the "server" each build
# starts marks itself up and sleeps, so no build is built or run.

setup() {
  script="$BATS_TEST_DIRNAME/../../../bench/run.sh"
  bench=$(cd "$BATS_TEST_DIRNAME/../../../bench" && pwd)
  export BENCH_TMP="$BATS_TEST_TMPDIR/tmp"
  export BENCH_RESULTS="$BATS_TEST_TMPDIR/results"
  export BENCH_CORES=4 BENCH_BOOT_TIMEOUT=5
  export BENCH_PHOENIX_REL="$BATS_TEST_TMPDIR/bin/calendex-rel"
  export CALLS="$BATS_TEST_TMPDIR/calls" UP="$BATS_TEST_TMPDIR/up"
  export CALENDEX_SECRET_KEY=bats-secret
  bin="$BATS_TEST_TMPDIR/bin"
  mkdir -p "$bin"
  : >"$CALLS"
  for tool in dropdb createdb goose; do
    stub "$tool" 'log'
  done
  stub psql 'log; case "$*" in *"SHOW server_version"*) echo 18.7 ;; esac'
  # The server stub: logs its env, marks /up as 200, then serves (sleeps).
  serve='log "env RAILS_ENV=${RAILS_ENV:-} MIX_ENV=${MIX_ENV:-} YJIT=${RUBY_YJIT_ENABLE:-} WEB_CONCURRENCY=${WEB_CONCURRENCY:-} THREADS=${RAILS_MAX_THREADS:-} SECRET_KEY_BASE=${SECRET_KEY_BASE:-} SOLID_QUEUE_IN_PUMA=${SOLID_QUEUE_IN_PUMA:-} GOMAXPROCS=${GOMAXPROCS:-} DATABASE_URL=$DATABASE_URL PORT=$PORT"; [ -n "${STUB_DIE:-}" ] && exit 1; touch "$UP"; exec sleep 30'
  stub bundle "case \"\$*\" in
    'exec puma -C config/puma.rb') $serve ;;
    'exec puma --version') echo 'puma version 8.1.3' ;;
    'exec rails runner'*) echo 'ruby 3.4.12|8.1.4|true|3|2' ;;
    'exec ruby'*) printf 1.7.2 ;;
    *) log ;;
  esac"
  stub mix 'log "$* MIX_ENV=$MIX_ENV"'
  stub calendex-rel "case \"\$1\" in
    start) $serve ;;
    rpc) echo '1.19.7|28|1.8.17|1.2.15|3.14.0|2.24.2|1.15.0|4|4|4|[reminder: [limit: 3]]|2000|[max_sessions: 1000, max_keep_alive_length: 0, keep_alive_timeout: 120000]' ;;
    *) log ;;
  esac"
  stub go "case \"\$1\" in
    build) log; out=\$(printf '%s\n' \"\$@\" | sed -n '/^-o\$/{n;p;}'); printf '#!/usr/bin/env bash\n%s\n' 'log() { echo \"\$(basename \"\$0\") \$*\" >>\"\$CALLS\"; }; $serve' >\"\$out\"; chmod +x \"\$out\" ;;
    version) printf 'x: go1.26.10\n\tdep\tgithub.com/jackc/pgx/v5\tv5.13.0\n\tdep\tgithub.com/gofiber/fiber/v3\tv3.7.0\n' ;;
  esac"
  # curl: /up is 200 once the server stub marked it; STUB_UP=1 forces it.
  stub curl 'case "$*" in
    *"/up"*) if [ -n "${STUB_UP:-}" ] || [ -f "$UP" ]; then printf 200; else printf 000; fi ;;
    *) printf 0.050 ;;
  esac'
  # The calendar connect (bench/connect-calendar.sh): logs, fails on STUB_NO_CONNECT.
  stub connect-calendar 'log; [ -z "${STUB_NO_CONNECT:-}" ]'
  export BENCH_CONNECT="$bin/connect-calendar"
  PATH="$bin:$PATH"
}

stub() {
  # log with no argument logs the stub's own call.
  printf '#!/usr/bin/env bash\nargs="$*"\nlog() { echo "$(basename "$0") ${*:-$args}" >>"$CALLS"; }\n%s\n' "$2" >"$bin/$1"
  chmod +x "$bin/$1"
}

teardown() {
  for f in "$BENCH_TMP"/*.pid; do
    [ -f "$f" ] && kill -KILL "$(cat "$f")" 2>/dev/null || true
  done
}

@test "no build is refused with usage" {
  run bash "$script"
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "unknown build is refused with usage" {
  run bash "$script" django
  [ "$status" -eq 2 ]
  [[ "$output" == usage:* ]]
}

@test "a port that already serves is refused before any database change" {
  STUB_UP=1 run bash "$script" rails
  [ "$status" -eq 1 ]
  [[ "$output" == *"already serves"* ]]
  ! grep -q '^dropdb' "$CALLS"
}

@test "a build still running is refused" {
  mkdir -p "$BENCH_TMP"
  (sleep 30 >/dev/null 2>&1 & echo "$!" >"$BENCH_TMP/go.pid")
  run bash "$script" go
  [ "$status" -eq 1 ]
  [[ "$output" == *"already running"* ]]
}

@test "rails: fresh database, assets, migrations, seed, production Puma" {
  run bash "$script" rails
  [ "$status" -eq 0 ]
  grep -q '^dropdb --if-exists --force -h localhost -U postgres calendex_bench_rails$' "$CALLS"
  grep -q '^createdb -h localhost -U postgres calendex_bench_rails$' "$CALLS"
  grep -q '^bundle exec rails assets:precompile$' "$CALLS"
  grep -q '^bundle exec rails db:migrate$' "$CALLS"
  grep -q "^psql .*-f $bench/seed.sql\$" "$CALLS"
  grep -q '^bundle env RAILS_ENV=production MIX_ENV= YJIT=1 WEB_CONCURRENCY=4 THREADS=3 SECRET_KEY_BASE=bats-secret SOLID_QUEUE_IN_PUMA=1 GOMAXPROCS= DATABASE_URL=postgres://postgres@localhost:5432/calendex_bench_rails PORT=3101$' "$CALLS"
  [ -f "$BENCH_TMP/rails.pid" ]
  grep -q '^| YJIT enabled | true (RUBY_YJIT_ENABLE=1) |$' "$BENCH_RESULTS/config-rails.md"
  grep -q '^| DB pool per process | 3 |$' "$BENCH_RESULTS/config-rails.md"
  grep -q '^| fake Google | `http://localhost:3110`, measured 50 ms' "$BENCH_RESULTS/config-rails.md"
  grep -q '^| calendar HTTP client | Net::HTTP, a new connection per call; one 2 s deadline per request' "$BENCH_RESULTS/config-rails.md"
}

@test "phoenix: prod release, migrations before start" {
  run bash "$script" phoenix
  [ "$status" -eq 0 ]
  grep -q '^mix release --overwrite --quiet MIX_ENV=prod$' "$CALLS"
  migrate=$(grep -n '^calendex-rel eval .*Ecto.Migrator' "$CALLS" | cut -d: -f1)
  seed=$(grep -n '^psql .*seed.sql' "$CALLS" | cut -d: -f1)
  start=$(grep -n '^calendex-rel env .* MIX_ENV=prod ' "$CALLS" | cut -d: -f1)
  [ "$migrate" -lt "$seed" ]
  [ "$seed" -lt "$start" ]
  grep -q '^| schedulers online | 4 of 4 (default) |$' "$BENCH_RESULTS/config-phoenix.md"
  grep -q '^| DB pool (Repo pool_size) | 4 |$' "$BENCH_RESULTS/config-phoenix.md"
  grep -q '^| calendar HTTP client | :httpc profile :calendex_calendar, `\[max_sessions: 1000, max_keep_alive_length: 0, keep_alive_timeout: 120000\]`; timeout and connect_timeout 2000 ms per request |$' "$BENCH_RESULTS/config-phoenix.md"
}

@test "go: release build, goose, GOMAXPROCS and pool = cores" {
  run bash "$script" go
  [ "$status" -eq 0 ]
  grep -q "^go build -trimpath -o $BENCH_TMP/calendex-go ./cmd/calendex\$" "$CALLS"
  grep -q '^goose -dir db/migrations postgres postgres://postgres@localhost:5432/calendex_bench_go up$' "$CALLS"
  grep -q 'GOMAXPROCS=4 DATABASE_URL=postgres://postgres@localhost:5432/calendex_bench_go?pool_max_conns=4 PORT=3103$' "$CALLS"
  grep -q '^| GOMAXPROCS | 4 |$' "$BENCH_RESULTS/config-go.md"
  grep -q '^| jackc/pgx/v5 | v5.13.0 |$' "$BENCH_RESULTS/config-go.md"
  grep -q '^| calendar HTTP client | net/http, one Client per process: Timeout = 2 \* time.Second (whole request); transport.MaxIdleConns = 0 // no total cap; transport.MaxIdleConnsPerHost = math.MaxInt |$' "$BENCH_RESULTS/config-go.md"
}

@test "go-fiber: the Fiber binary on 3104, its own database, prefork off in the config" {
  run bash "$script" go-fiber
  [ "$status" -eq 0 ]
  grep -q "^go build -trimpath -o $BENCH_TMP/calendex-go-fiber ./cmd/calendex-fiber\$" "$CALLS"
  grep -q '^goose -dir db/migrations postgres postgres://postgres@localhost:5432/calendex_bench_go_fiber up$' "$CALLS"
  grep -q 'GOMAXPROCS=4 DATABASE_URL=postgres://postgres@localhost:5432/calendex_bench_go_fiber?pool_max_conns=4 PORT=3104$' "$CALLS"
  grep -q '^| GOMAXPROCS | 4 |$' "$BENCH_RESULTS/config-go-fiber.md"
  grep -q '^| gofiber/fiber/v3 | v3.7.0 |$' "$BENCH_RESULTS/config-go-fiber.md"
  grep -q '^| Fiber prefork | off: ' "$BENCH_RESULTS/config-go-fiber.md"
  [ -f "$BENCH_TMP/go-fiber.pid" ]
}

@test "a server that exits before /up fails and leaves no pid file" {
  STUB_DIE=1 run bash "$script" go
  [ "$status" -eq 1 ]
  [[ "$output" == *"exited before /up answered 200"* ]]
  [ ! -f "$BENCH_TMP/go.pid" ]
}

@test "the calendar is connected once the server is up, and the config says so" {
  run bash "$script" go
  [ "$status" -eq 0 ]
  start=$(grep -n '^calendex-go env ' "$CALLS" | cut -d: -f1)
  connect=$(grep -n '^connect-calendar go$' "$CALLS" | cut -d: -f1)
  [ "$start" -lt "$connect" ]
  grep -q '^| calendar | connected through the fake OAuth' "$BENCH_RESULTS/config-go.md"
}

@test "a failed calendar connect fails the run and names stop.sh" {
  STUB_NO_CONNECT=1 run bash "$script" rails
  [ "$status" -eq 1 ]
  [[ "$output" == *"calendar connect failed"* ]]
  [[ "$output" == *"bench/stop.sh rails"* ]]
  [ ! -f "$BENCH_RESULTS/config-rails.md" ]
}

@test "the server leads its own process group, so bench/stop.sh can signal all of it (bench B10)" {
  run bash "$script" go
  [ "$status" -eq 0 ]
  pid=$(cat "$BENCH_TMP/go.pid")
  [ "$(ps -o pgid= -p "$pid" | tr -d ' ')" = "$pid" ]
}
