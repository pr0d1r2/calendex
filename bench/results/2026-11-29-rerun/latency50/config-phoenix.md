# phoenix: effective server configuration

Written by `bench/run.sh phoenix` on 2026-11-29 08:48 UTC (root C8, bench:C4).

| setting | value |
|---|---|
| machine | Mac16,12, Apple M4 |
| OS | macOS 26.7.2 |
| cores | 10 |
| RAM | 16 GiB |
| PostgreSQL | 18.7 |
| database | calendex_bench_phoenix, migrated from empty, bench/seed.sql loaded |
| port | 3102 |
| fake Google | `http://localhost:3110`, measured 53 ms per request; bench runs need FAKE_GOOGLE_LATENCY_MS=50 (root V13), set where the fake is started |
| calendar | connected through the fake OAuth (bench/connect-calendar.sh), free/busy fetched per slot page & booking POST (root V5) |
| SMTP | `smtp://localhost:1025` (Mailpit) |
| elixir | 1.19.7 |
| OTP | 28 |
| phoenix | 1.8.17 |
| phoenix_live_view | 1.2.15 |
| ecto_sql | 3.14.0 |
| oban | 2.24.2 |
| bandit | 1.15.0 |
| MIX_ENV | prod (release) |
| schedulers online | 10 of 10 (default) |
| DB pool (Repo pool_size) | 10 |
| Oban queues | `[auth_magic_link: [limit: 3], booking_notice: [limit: 3], reminder: [limit: 3]]` |
| calendar HTTP client | :httpc profile :calendex_calendar, `[max_sessions: 1000, max_keep_alive_length: 0, keep_alive_timeout: 120000]`; timeout and connect_timeout 2000 ms per request |
