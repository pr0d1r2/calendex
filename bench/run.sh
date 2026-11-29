#!/usr/bin/env bash
# Builds one build and starts it in production mode for the bench
# (bench:T2, bench:C3, root C8), against a fresh database
# `calendex_bench_<build>` migrated by the build's own command and loaded
# with bench/seed.sql. The server runs in the background on its root §I
# port; bench/stop.sh <build> stops it. The effective configuration goes to
# bench/results/config-<build>.md (root C8: configs published with numbers).
#
#   rails    production env, YJIT, Puma workers = cores, Rails 8 default
#            threads (3), assets precompiled, SECRET_KEY_BASE from
#            CALENDEX_SECRET_KEY, Solid Queue inside Puma (rails C4)
#   phoenix  MIX_ENV=prod release, default schedulers, migrations first
#   go       release build (-trimpath), GOMAXPROCS = cores
#   go-fiber the same Go core on Fiber v3 (cmd/calendex-fiber): release
#            build, GOMAXPROCS = cores, one process (prefork off, go C6)
#
# DB pool per process = threads | schedulers | GOMAXPROCS (root C8).
#
# The server leads its own process group (pgid = the recorded pid), so
# bench/stop.sh signals Puma's workers, Solid Queue's processes and the
# BEAM's children with it (bench B10). macOS ships no setsid(1); bash's
# job control (`set -m`) gives a background job its own group, with no
# new tool in the dev shell.
#
# The fake Google (root C5) is not started here: it runs on 3110 with its
# own FAKE_GOOGLE_LATENCY_MS, which bench runs need at 50 (root V13:
# `bench/fake-google.sh start 50`); the latency this script measures is
# written to the config file. Once the server is up, the owner's calendar
# is connected through the fake OAuth (bench/connect-calendar.sh,
# bench:T6), so every slot page and booking POST pays the real free/busy
# HTTP call (root V5).
#
# usage: bench/run.sh rails|phoenix|go|go-fiber
set -euo pipefail

usage() {
  echo 'usage: bench/run.sh rails|phoenix|go|go-fiber' >&2
  exit 2
}

[ "$#" -eq 1 ] || usage
build=$1
case "$build" in
rails) port=3101 ;;
phoenix) port=3102 ;;
go) port=3103 ;;
go-fiber) port=3104 ;;
*) usage ;;
esac

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
root=$(dirname "$here")
tmp=${BENCH_TMP:-$here/tmp}
results=${BENCH_RESULTS:-$here/results}
server=${CALENDEX_PG_SERVER:-postgres://postgres@localhost:5432}
boot_timeout=${BENCH_BOOT_TIMEOUT:-180}
cores=${BENCH_CORES:-$(sysctl -n hw.ncpu 2>/dev/null || nproc)}
db=calendex_bench_${build//-/_}
pidfile=$tmp/$build.pid
log=$tmp/$build.log

export PORT=$port
export DATABASE_URL=$server/$db
export SMTP_URL=${SMTP_URL:-smtp://localhost:1025}
export CALENDEX_OWNER_EMAIL=${CALENDEX_OWNER_EMAIL:-owner@example.com}
export CALENDEX_TIME_ZONE=${CALENDEX_TIME_ZONE:-Europe/Warsaw}
export CALENDEX_SECRET_KEY=${CALENDEX_SECRET_KEY:-calendex-bench-secret-key-local-only-0123456789abcdef}
export GOOGLE_API_BASE=${GOOGLE_API_BASE:-http://localhost:3110}
export GOOGLE_OAUTH_BASE=${GOOGLE_OAUTH_BASE:-http://localhost:3110}
export GOOGLE_CLIENT_ID=${GOOGLE_CLIENT_ID:-calendex-local}
export GOOGLE_CLIENT_SECRET=${GOOGLE_CLIENT_SECRET:-calendex-local-secret}

up() {
  [ "$(curl -s -o /dev/null -w '%{http_code}' "http://localhost:$port/up")" = 200 ]
}

say() { echo "run: $build: $*" >&2; }

mkdir -p "$tmp" "$results"
if [ -f "$pidfile" ] && kill -0 "$(cat "$pidfile")" 2>/dev/null; then
  say "already running (pid $(cat "$pidfile")); bench/stop.sh $build first"
  exit 1
fi
if up; then
  say "port $port already serves; one build at a time (bench:C3)"
  exit 1
fi

say "fresh database $db"
dropdb --if-exists --force -h localhost -U postgres "$db"
createdb -h localhost -U postgres "$db"

rails_env() {
  export RAILS_ENV=production RUBY_YJIT_ENABLE=1 BUNDLE_WITHOUT=development:test
  export SECRET_KEY_BASE=$CALENDEX_SECRET_KEY RAILS_MAX_THREADS=3
  export WEB_CONCURRENCY=$cores SOLID_QUEUE_IN_PUMA=1
  # macOS aborts a forked child that touches an Objective-C class the
  # parent was initializing (Puma workers, the Solid Queue supervisor);
  # Apple's switch turns that check off. Not a tuning knob.
  export OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES
}

phoenix_env() {
  export MIX_ENV=prod RELEASE_NODE=calendex_bench
}

go_env() {
  export GOMAXPROCS=$cores CALENDEX_ENV=production
  DATABASE_URL="$DATABASE_URL?pool_max_conns=$cores"
}

rel=${BENCH_PHOENIX_REL:-$root/phoenix/_build/prod/rel/calendex/bin/calendex}
gobin=$tmp/calendex-$build
gocmd=./cmd/calendex
[ "$build" = go-fiber ] && gocmd=./cmd/calendex-fiber

case "$build" in
rails)
  rails_env
  say "assets:precompile, db:migrate"
  # SCHEMA names a file that does not exist: db:migrate runs every
  # migration instead of loading db/schema.rb (rails B2).
  (cd "$root/rails" && bundle exec rails assets:precompile &&
    SCHEMA="$tmp/rails-schema.rb" bundle exec rails db:migrate) >"$tmp/$build-build.log" 2>&1
  ;;
phoenix)
  phoenix_env
  say "mix release, migrations"
  (cd "$root/phoenix" && mix compile && mix release --overwrite --quiet) >"$tmp/$build-build.log" 2>&1
  "$rel" eval 'Application.load(:calendex); {:ok, _, _} = Ecto.Migrator.with_repo(Calendex.Repo, &Ecto.Migrator.run(&1, :up, all: true))' >>"$tmp/$build-build.log" 2>&1
  ;;
go | go-fiber)
  go_env
  say "go build -trimpath $gocmd, goose up"
  (cd "$root/go" && env -u GIT_DIR -u GIT_INDEX_FILE -u GIT_WORK_TREE go build -trimpath -o "$gobin" "$gocmd" &&
    goose -dir db/migrations postgres "$server/$db" up) >"$tmp/$build-build.log" 2>&1
  ;;
esac

say "seed bench/seed.sql"
psql -X -q -v ON_ERROR_STOP=1 -d "$server/$db" -f "$here/seed.sql" >>"$tmp/$build-build.log" 2>&1

say "start on $port, log $log"
set -m
case "$build" in
rails) (cd "$root/rails" && exec nohup bundle exec puma -C config/puma.rb) >"$log" 2>&1 & ;;
phoenix) (exec nohup "$rel" start) >"$log" 2>&1 & ;;
go | go-fiber) (exec nohup "$gobin") >"$log" 2>&1 & ;;
esac
echo "$!" >"$pidfile"
set +m

waited=0
until up; do
  if ! kill -0 "$(cat "$pidfile")" 2>/dev/null; then
    say "server exited before /up answered 200"
    tail -n 40 "$log" >&2
    rm -f "$pidfile"
    exit 1
  fi
  if [ "$waited" -ge "$boot_timeout" ]; then
    say "no 200 from /up after ${boot_timeout}s"
    exit 1
  fi
  sleep 1
  waited=$((waited + 1))
done
say "up after ${waited}s (pid $(cat "$pidfile"))"

say "connect calendar (fake OAuth)"
if ! "${BENCH_CONNECT:-$here/connect-calendar.sh}" "$build" >>"$tmp/$build-build.log" 2>&1; then
  say "calendar connect failed (log ${tmp}/$build-build.log); server left up: bench/stop.sh $build"
  exit 1
fi

# Effective configuration (root C8), read from the running server where
# the stack lets us, else from the same environment.
pid=$(cat "$pidfile")
latency=$(curl -s -o /dev/null -w '%{time_total}' "$GOOGLE_API_BASE/" | awk '{ printf "%d", $1 * 1000 }')

rails_rows() {
  local workers info
  workers=$( (pgrep -P "$pid" -f 'cluster worker' || true) | wc -l | tr -d ' ')
  info=$(cd "$root/rails" && bundle exec rails runner \
    'puts [RUBY_DESCRIPTION, Rails.version, RubyVM::YJIT.enabled?, ActiveRecord::Base.connection_pool.size, Calendar::Http::TIMEOUT].join("|")' 2>/dev/null)
  IFS='|' read -r ruby railsv yjit pool calendar_timeout <<<"$info"
  echo "| ruby | $ruby |"
  echo "| rails | $railsv |"
  echo "| puma | $(cd "$root/rails" && bundle exec puma --version 2>/dev/null) |"
  echo "| solid_queue | $(cd "$root/rails" && bundle exec ruby -e 'require "solid_queue/version"; print SolidQueue::VERSION' 2>/dev/null) |"
  echo "| RAILS_ENV | $RAILS_ENV |"
  echo "| YJIT enabled | $yjit (RUBY_YJIT_ENABLE=$RUBY_YJIT_ENABLE) |"
  echo "| Puma workers | $workers running (WEB_CONCURRENCY=$WEB_CONCURRENCY) |"
  echo "| Puma threads per worker | $RAILS_MAX_THREADS min, $RAILS_MAX_THREADS max |"
  echo "| DB pool per process | $pool |"
  echo "| Solid Queue | in Puma (SOLID_QUEUE_IN_PUMA), config/queue.yml: 1 dispatcher, 1 worker process, 3 threads |"
  echo "| assets | precompiled (Propshaft) |"
  echo "| macOS fork | OBJC_DISABLE_INITIALIZE_FORK_SAFETY=$OBJC_DISABLE_INITIALIZE_FORK_SAFETY |"
  echo "| calendar HTTP client | Net::HTTP, a new connection per call; one $calendar_timeout s deadline per request for connect and every write and read (Calendar::Http::TIMEOUT, rails calendar V3) |"
}

phoenix_rows() {
  local info
  info=$("$rel" rpc 'IO.puts(Enum.join([System.version(), System.otp_release(), Application.spec(:phoenix, :vsn), Application.spec(:phoenix_live_view, :vsn), Application.spec(:ecto_sql, :vsn), Application.spec(:oban, :vsn), Application.spec(:bandit, :vsn), System.schedulers_online(), System.schedulers(), Calendex.Repo.config()[:pool_size], inspect(Oban.config().queues), Calendex.Calendar.Settings.get().timeout, inspect(elem(:httpc.get_options([:max_sessions, :max_keep_alive_length, :keep_alive_timeout], :calendex_calendar), 1))], "|"))' 2>/dev/null)
  IFS='|' read -r elixir otp phx lv ecto oban bandit online schedulers pool queues calendar_timeout httpc <<<"$info"
  echo "| elixir | $elixir |"
  echo "| OTP | $otp |"
  echo "| phoenix | $phx |"
  echo "| phoenix_live_view | $lv |"
  echo "| ecto_sql | $ecto |"
  echo "| oban | $oban |"
  echo "| bandit | $bandit |"
  echo "| MIX_ENV | $MIX_ENV (release) |"
  echo "| schedulers online | $online of $schedulers (default) |"
  echo "| DB pool (Repo pool_size) | $pool |"
  echo "| Oban queues | \`$queues\` |"
  echo "| calendar HTTP client | :httpc profile :calendex_calendar, \`$httpc\`; timeout and connect_timeout $calendar_timeout ms per request |"
}

# go_rows [module...]: the binary's Go and the versions of the modules
# named (default: chi's stack), then the settings both Go stacks share.
go_rows() {
  local mods
  mods=$(go version -m "$gobin")
  echo "| go | $(head -n 1 <<<"$mods" | awk '{ print $2 }') |"
  [ "$#" -gt 0 ] || set -- github.com/go-chi/chi/v5 github.com/a-h/templ github.com/jackc/pgx/v5 github.com/riverqueue/river
  for m in "$@"; do
    echo "| ${m#github.com/} | $(awk -v m="$m" '$1 == "dep" && $2 == m { print $3 }' <<<"$mods") |"
  done
  echo "| build | \`go build -trimpath\` (release, no race detector) |"
  echo "| GOMAXPROCS | $GOMAXPROCS |"
  echo "| DB pool (pgxpool pool_max_conns) | $cores |"
  # Read from the source: the binary has no endpoint that reports them.
  echo "| calendar HTTP client | net/http, one Client per process: $(grep -oE '^const Timeout = .*' "$root/go/internal/calendar/calendar.go" | sed 's/^const //') (whole request); $(grep -oE 'transport\.MaxIdleConns(PerHost)? = .*' "$root/go/internal/calendar/calendar.go" | paste -sd ';' - | sed 's/;/; /g') |"
  echo "| River queues | one per job kind, MaxWorkers from go/internal/app/app.go: $(grep -oE '[A-Za-z]+Jobs += [0-9]+' "$root/go/internal/app/app.go" | tr -s ' ' | paste -sd ',' - | sed 's/,/, /g') |"
}

# go-fiber: Fiber's stack in place of chi's (the binary links chi through
# the shell, unused), then Fiber's settings (go C6, go/internal/web/README.md).
go_fiber_rows() {
  go_rows github.com/gofiber/fiber/v3 github.com/valyala/fasthttp github.com/a-h/templ github.com/jackc/pgx/v5 github.com/riverqueue/river
  echo "| Fiber prefork | off: one process keeps one River client and one DB pool (root C8 rule); macOS SO_REUSEPORT does not balance |"
  echo "| Fiber config | fiberweb.Config(): Fiber defaults (Concurrency 262144, 4 MiB body limit) but chi parity: StrictRouting, CaseSensitive, DisableHeadAutoRegister, DisableDefaultContentType, DisableFlashMessages, ReadTimeout 5s |"
}

{
  echo "# $build: effective server configuration"
  echo
  echo "Written by \`bench/run.sh $build\` on $(date -u '+%Y-%m-%d %H:%M UTC') (root C8, bench:C4)."
  echo
  echo "| setting | value |"
  echo "|---|---|"
  echo "| machine | $(sysctl -n hw.model 2>/dev/null || uname -m), $(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -p) |"
  echo "| OS | $(sw_vers -productName 2>/dev/null || uname -s) $(sw_vers -productVersion 2>/dev/null || uname -r) |"
  echo "| cores | $cores |"
  echo "| RAM | $(($(sysctl -n hw.memsize 2>/dev/null || echo 0) / 1073741824)) GiB |"
  echo "| PostgreSQL | $(psql -X -At -d "$server/$db" -c 'SHOW server_version') |"
  echo "| database | $db, migrated from empty, bench/seed.sql loaded |"
  echo "| port | $port |"
  echo "| fake Google | \`$GOOGLE_API_BASE\`, measured $latency ms per request; bench runs need FAKE_GOOGLE_LATENCY_MS=50 (root V13), set where the fake is started |"
  echo "| calendar | connected through the fake OAuth (bench/connect-calendar.sh), free/busy fetched per slot page & booking POST (root V5) |"
  echo "| SMTP | \`$SMTP_URL\` (Mailpit) |"
  "${build//-/_}_rows"
} >"$results/config-$build.md"
say "config in ${results#"$root"/}/config-$build.md"
