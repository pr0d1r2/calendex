# go-fiber: effective server configuration

Written by `bench/run.sh go-fiber` on 2026-11-29 08:57 UTC (root C8, bench:C4).

| setting | value |
|---|---|
| machine | Mac16,12, Apple M4 |
| OS | macOS 26.7.2 |
| cores | 10 |
| RAM | 16 GiB |
| PostgreSQL | 18.7 |
| database | calendex_bench_go_fiber, migrated from empty, bench/seed.sql loaded |
| port | 3104 |
| fake Google | `http://localhost:3110`, measured 53 ms per request; bench runs need FAKE_GOOGLE_LATENCY_MS=50 (root V13), set where the fake is started |
| calendar | connected through the fake OAuth (bench/connect-calendar.sh), free/busy fetched per slot page & booking POST (root V5) |
| SMTP | `smtp://localhost:1025` (Mailpit) |
| go | go1.26.10 |
| gofiber/fiber/v3 | v3.7.0 |
| valyala/fasthttp | v1.78.0 |
| a-h/templ | v0.3.1001 |
| jackc/pgx/v5 | v5.13.0 |
| riverqueue/river | v0.51.2 |
| build | `go build -trimpath` (release, no race detector) |
| GOMAXPROCS | 10 |
| DB pool (pgxpool pool_max_conns) | 10 |
| calendar HTTP client | net/http, one Client per process: Timeout = 2 * time.Second (whole request); transport.MaxIdleConns = 0 // no total cap; transport.MaxIdleConnsPerHost = math.MaxInt |
| River queues | one per job kind, MaxWorkers from go/internal/app/app.go: magicLinkJobs = 2, noticeJobs = 5, reminderJobs = 2 |
| Fiber prefork | off: one process keeps one River client and one DB pool (root C8 rule); macOS SO_REUSEPORT does not balance |
| Fiber config | fiberweb.Config(): Fiber defaults (Concurrency 262144, 4 MiB body limit) but chi parity: StrictRouting, CaseSensitive, DisableHeadAutoRegister, DisableDefaultContentType, DisableFlashMessages, ReadTimeout 5s |
