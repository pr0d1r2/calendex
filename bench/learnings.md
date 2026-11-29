# Cross-language learnings

One row per learning a wave worker reported (root V17, T15): a technique
one build has that another should copy, or a gap. `port to` names the
builds that should take it; `status` is `open`, `ported` or `rejected`
with a reason. Rows feed `bench/parity.md` when they touch the gate.

| date | from | node | learning | port to | status |
|---|---|---|---|---|---|
| 2026-11-22 | rails | mail | an inspectable outbox comes free (`ActionMailer::Base.deliveries`); Go needed a 150-line fake SMTP server | go | open |
| 2026-11-22 | go | mail | tests read the wire bytes back with standard MIME parsers; Rails specs inspect mail objects before encoding | rails, phoenix | open |
| 2026-11-22 | go | mail | fake SMTP refuses any single step (greeting, AUTH, MAIL, RCPT, DATA, end) ∴ every delivery failure path tested; Rails never exercises SMTP failures | rails, phoenix | open |
| 2026-11-22 | go | mail | mirror rule leaves no home for shared test helpers (no `testhelpers_test.go`) | go (gate rule) | open |
| 2026-11-22 | phoenix | mail | real SMTP round trip read back through the Mailpit API catches missing libs and mangled MIME; Rails tests only the `:test` delivery method | rails | open |
| 2026-11-22 | phoenix | mail | `now` passed as an argument (`Ics.build/4`) replaces time travel in tests | rails | open |
| 2026-11-22 | rails | mail | ActionMailer sends ASCII attachments 7bit; Swoosh and Go force base64 (same decoded bytes) | - | rejected: no behaviour difference |
| 2026-11-22 | phoenix | mail | Credo caps a module at 10 dependencies ∴ facade + internals shape; Rails has no such cop | rails | open |
| 2026-11-22 | phoenix | auth | CSRF per test conn (`plug_skip_csrf_protection`) is async-safe; Rails flips a global `allow_forgery_protection` | rails | open |
| 2026-11-22 | phoenix | auth | one guard covers HTTP and socket (`on_mount` + `redirect(status: 303)`) | - | open |
| 2026-11-22 | rails | auth | guard inherited from `Auth::AdminController`; Phoenix modules must each remember `plug`/`on_mount` ∴ candidate custom Credo check "every /admin module uses RequireOwner" | phoenix | open |
| 2026-11-22 | phoenix | auth | router → node controller refs are runtime dispatch: Boundary and packwerk both blind to routes; candidate: route-table check against hub graph | rails, phoenix, go | open |
| 2026-11-22 | phoenix | auth | one-queue-per-Oban-worker Credo check still TODO (first worker landed) | phoenix | open |
| 2026-11-22 | go | auth | single-use redeem as one conditional UPDATE checked by rows affected; Rails locks, selects, updates | rails | open |
| 2026-11-22 | rails | auth | session, flash, CSRF ship with the stack; Go wrote ~150 lines and a late session write after the response is lost | go | open |
| 2026-11-22 | go | auth | `CrossOriginProtection` (Fetch metadata) refuses cross-site POST even with a valid token; Rails & Phoenix lack a default | rails, phoenix | open |
| 2026-11-22 | go | auth | guard on the whole `/admin` prefix ∴ no node can forget it (unknown /admin path w/o session → 303, not 404) | phoenix | open |
| 2026-11-22 | go | auth | go-job-queue gate row still TODO (first River job landed; covered by a test only) | go | open |
| 2026-11-22 | rails | calendar | WebMock stubs HTTP globally; Phoenix async tests need a per-process settings override (test seam in prod code) | phoenix | open |
| 2026-11-22 | phoenix | calendar | Bypass = real socket per test ∴ transport code runs every test; a stub hid Rails calendar B1 | rails | open |
| 2026-11-22 | phoenix | calendar | timeouts in tests shortened only where a test waits one out; tight test timeouts flake under the parallel gate | rails, go | open |
| 2026-11-22 | phoenix | calendar | hook compiles the working tree, not the staged set ∴ split commits refused by unstaged files | phoenix (gate) | open |
| 2026-11-22 | go | calendar | smoke tests against the real fake Google live in the normal suite and fail (not skip) when it is down | rails | open |
| 2026-11-22 | rails | calendar | WebMock request-count assertions; Go hand-wrote a recording fake Google per node ∴ candidate shared Go test helper | go | open |
| 2026-11-22 | go | calendar | sign in tests through the real magic-link route inside the rolled-back transaction: no test-only API | rails, phoenix | open |
| 2026-11-22 | phoenix | availability | shared executable fixture for question label → key (like `fixtures/slots`) would have caught Rails `parameterize` keeping `-` | rails, phoenix, go | open |
| 2026-11-22 | phoenix | availability | Ecto 3.10+ turns a blank field into its default (blank buffer → 0) unless `empty_values: []`; check Go's form decoding too | go | open |
| 2026-11-22 | phoenix | availability | Boundary `{Namespace, :all}` exports beat Rails' `app/public` folder; Credo counts the Boundary manifest as dependencies | rails | open |
| 2026-11-22 | go | availability | uniqueness & overlap as one atomic statement ("no row" = refused): half the queries, never aborts a transaction | rails, phoenix | open |
| 2026-11-22 | rails | availability | method override, flash, i18n, checkbox casting ship with Rails; Go copies locale words as constants that can drift | go | open |
| 2026-11-22 | go | availability | tests insert rows that skip validation to prove DB checks refuse them | phoenix | open |
| 2026-11-22 | go | availability | Go test step not in pre-commit hook; Rails & Phoenix run tests at push too ∴ same gap in all three by design (push stage) | - | rejected: push-stage by design (scripts C1) |
| 2026-11-22 | rails | slots | TZInfo `periods_for_local` lists every period for a local time; Go's `time.Date` silently guesses on skipped/repeated times ∴ explicit offset check needed | go | ported |
| 2026-11-22 | go | slots | bad input (`HH:MM` unparsable, zero duration) is an explicit `error`; Rails raises — document both failure modes | rails | open |
| 2026-11-22 | phoenix | slots | `DateTime.from_naive/3` names the DST outcome (`:ok`, `:ambiguous`, `:gap`); Rails infers it from `periods_for_local`, Go probes offsets | go, rails | open |
| 2026-11-22 | phoenix | slots | strict Credo (no nested calls, one pipe per line) ~doubles line count of small arithmetic helpers | - | open |
| 2026-11-22 | rails | availability | key transliteration = I18n default table; Phoenix & Go hand-copied partial tables ∴ rare letters diverge; candidate: generate one table into `fixtures/` for all builds | phoenix, go | open |
| 2026-11-22 | all | availability | data tables shared as generated fixtures beat hand copies; changing a shared fixture must trigger every build's tests (gate globs) | rails, phoenix, go | ported |
| 2026-11-22 | all | availability | pklith drops a check row no `## types` row names (silently) | pklith (upstream) | open |
| 2026-11-22 | phoenix | booking | race must run over real HTTP: in-process races serialise on the pool and hide `40P01` deadlocks | rails, go | open |
| 2026-11-22 | phoenix | booking | `exclusion_constraint/3` returns the violation as an error, no rescue; Rails needs `rescue_from` | rails | open |
| 2026-11-22 | phoenix | booking | async sandboxed tests expose exclusion blocking between parallel transactions; per-worker DBs hide it | rails, go | open |
| 2026-11-22 | phoenix | booking | `mix format` inputs miss `priv/repo/seeds.exs` | phoenix (gate) | open |
| 2026-11-22 | go | booking | River `InsertTx`: job in the same transaction as the change ∴ a refused insert leaves no job (Phoenix does the same; Rails enqueues after commit) | rails | open |
| 2026-11-22 | go | booking | no `db:seed` in Go ∴ contract seed via psql; candidate: one `bench/seed.sql` for all builds | go, bench | open |
| 2026-11-22 | go | booking | global advisory lock removes the deadlock but serialises every booking write: a mechanism other builds lack (root C4) ∴ retry-only like the others | go | open |
| 2026-11-22 | rails | reminder | `ActiveSupport::Notifications` keeps a raising subscriber; `:telemetry` silently detaches it ∴ Phoenix subscribers rescue & log; Go's hook should guard too | phoenix, go | ported |
| 2026-11-22 | phoenix | reminder | Oban test helpers JSON-round-trip job args before `perform_job`; Rails `perform_now` skips serialisation | rails | open |
| 2026-11-22 | phoenix | booking | `EventsTest` announces an id without a DB connection; should use `DataCase` (log noise in suite) | phoenix | open |
| 2026-11-22 | go | booking | exclusion-only + 40P01 retry has a latency tail: chained deadlocks wait `deadlock_timeout` (1 s) each; watch the race scenario's p99 in every build | rails, phoenix, go | open |
| 2026-11-22 | go | reminder | arch-lint applies to tests ∴ node uses an interface + one wiring-level end-to-end test; Rails specs load the whole app | rails | open |
| 2026-11-22 | go | reminder | River `Subscribe(EventKindJobCompleted)` runs a real scheduled job against the DB in tests; Rails' test adapter never touches Solid Queue tables | rails | open |
| 2026-11-22 | rails | booking | deadlock needs real request parallelism: 1 Puma process never deadlocked in 15 runs, 2 workers did in 1/10 ∴ race only meaningful with ≥ 2 processes | rails, phoenix, go | ported |
| 2026-11-22 | rails | booking | a real 40P01 is reproducible in a spec: two transactions each hold an uncommitted row, then insert over the other's | phoenix, go | open |
| 2026-11-22 | rails | gate | eval coverage of a template resets when it recompiles (stubs, missing strict locals) ∴ order-dependent coverage; guard raises on a 2nd compile | phoenix, go | open |
| 2026-11-22 | phoenix | slots | slot page keeps a ~250–300 ms tail at a roughly fixed count per second (p95 ~268 ms at 100/s, 105 ms at 800/s, every run); Rails and Go pay the same 50 ms fake Google call without it; cause: httpc queued up to 5 requests on each busy connection (phoenix calendar B1), fixed by `max_sessions` | phoenix | ported (phoenix calendar B1) |
| 2026-11-22 | bench | gate | macOS `footprint` bills a shared copy-on-write page to one process, so a forked server tree sums without double counting; summed RSS counted Puma workers' shared pages once per worker | - | ported (bench T7) |
