# rails: effective server configuration

Written by `bench/run.sh rails` on 2026-11-29 08:54 UTC (root C8, bench:C4).

| setting | value |
|---|---|
| machine | Mac16,12, Apple M4 |
| OS | macOS 26.7.2 |
| cores | 10 |
| RAM | 16 GiB |
| PostgreSQL | 18.7 |
| database | calendex_bench_rails, migrated from empty, bench/seed.sql loaded |
| port | 3101 |
| fake Google | `http://localhost:3110`, measured 52 ms per request; bench runs need FAKE_GOOGLE_LATENCY_MS=50 (root V13), set where the fake is started |
| calendar | connected through the fake OAuth (bench/connect-calendar.sh), free/busy fetched per slot page & booking POST (root V5) |
| SMTP | `smtp://localhost:1025` (Mailpit) |
| ruby | ruby 3.4.12 (2026-10-23 revision 366f5fdc00) +YJIT +PRISM [arm64-darwin25] |
| rails | 8.1.4.1 |
| puma | puma version 8.1.3 |
| solid_queue | 1.7.2 |
| RAILS_ENV | production |
| YJIT enabled | true (RUBY_YJIT_ENABLE=1) |
| Puma workers | 10 running (WEB_CONCURRENCY=10) |
| Puma threads per worker | 3 min, 3 max |
| DB pool per process | 3 |
| Solid Queue | in Puma (SOLID_QUEUE_IN_PUMA), config/queue.yml: 1 dispatcher, 1 worker process, 3 threads |
| assets | precompiled (Propshaft) |
| macOS fork | OBJC_DISABLE_INITIALIZE_FORK_SAFETY=YES |
| calendar HTTP client | Net::HTTP, a new connection per call; one 2 s deadline per request for connect and every write and read (Calendar::Http::TIMEOUT, rails calendar V3) |
