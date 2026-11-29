# SPEC

## §G GOAL

`calendex` — minimal self-hosted scheduler, 1 owner: event types, weekly availability, free slots, booking, invites, cancel, reschedule, reminder. built 3× from this spec (Rails 8, Phoenix LiveView, Go; Go w/ 2 web stacks, chi & Fiber, owner 2026-11-22) on 1 machine ∴ answer: replace Rails w/ Phoenix | Go? runtime numbers + agent effort + defects + fleet tooling parity (D22, D26).

## §F FEDERATION

dir|owns|⊥owns|tokens
nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose|gate config (`scripts`), app code (`rails`, `phoenix`, `go`)|-
scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder|toolchains (`nix`), app code|-
fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`|app code, bench scripts|-
bench|k6 scripts, shared contract suite, seed data, results & effort log|app code, services (`nix`)|-
rails|rails build: Rails 8, Hotwire, Solid Queue|product law (root), other builds|-
phoenix|phoenix build: Phoenix LiveView, Ecto, Oban|product law (root), other builds|-
go|go build: chi, templ + htmx, pgx + sqlc, River|product law (root), other builds|-
corpus|feature corpus ∀ build|code, product law (root)|-
analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect|product code & law, app DBs|-

## §N NAV

rel|path|lens
up|-|-
self|.|-

## §C CONSTRAINTS

- C1: builds (D2, D13, D26, D29): `rails` = Rails 8, Hotwire, Solid Queue · `phoenix` = Phoenix LiveView, Ecto, Oban · `go` = chi, templ + htmx, pgx + sqlc, River · `go-fiber` (owner, 2026-11-22) = same Go module & core below HTTP, Fiber v3 on fasthttp ⊥ chi on net/http; own binary & port; counts as build ∀ V, C8, C11, bench; each Go stack judged as own challenger (C17). ∀ build server-rendered, 1 PostgreSQL DB, jobs in that DB.
- C2: PostgreSQL same major ∀ build, 1 local server; DB per build & per test worker (D13, D25, D29).
- C3: local only, owner's macOS machine: ⊥ deploy, domain, real mail provider, live Google (D16, D18).
- C4: simplicity (D17): ⊥ cache, search engine | service 1 build lacks. feature much harder in 1 stack → cut, ⊥ worked around.
- C5: Google forged (D18, D31): `fixtures` fake server on localhost serves calendar API (free/busy, event insert w/ Meet link) & OAuth (authorize, token, refresh, revoke) from `fixtures/google/*.json`. ∀ build real HTTP to it; tests ∀ build load same JSON. deviation from paradigm `docs/RUBY.md` recorded-cassette rule: no real responses exist.
- C6: fake server in Rust, neutral to compared stacks.
- C7: mail = SMTP → 1 local Mailpit ∀ build (D30).
- C8: tuning = framework production guidance sized to cores (D33): Rails prod env, YJIT, Puma workers = cores, Rails 8 default threads · Phoenix `MIX_ENV=prod` release, default schedulers · Go (both stacks) release build, `GOMAXPROCS` = cores; Fiber prefork off (`go` C6). 1 PostgreSQL config; DB pool per process = threads | schedulers | `GOMAXPROCS`. configs published w/ numbers.
- C9: product law lives here; build nodes implement & cite `.:Vn`, ⊥ restate. build deviation = §B row in build node + root reconcile (D25, D34).
- C10: federation = sherd DAG. product nodes, same names ∀ build: `auth`, `mail`, `availability`, `calendar`, `slots`, `booking`, `reminder` under hub `rails/packs` (packwerk pack), `phoenix/lib` (Boundary), `go/internal` (go-arch-lint) (D25, D29). splits by hand: sherd code verbs read Rust only.
- C11: waves (D25, D27, D34): Rails first; root spec frozen after Rails reconcile; then Phoenix & Go parallel, 1 worker per node per build, own worktree; same model & wave prompts ∀ build. per wave & build record: agent turns, gate refusals, defects after green, wall time → `bench/effort.md`.
- C12: tooling parity (D23, D24, D26): Phoenix & Go gates copy paradigm `docs/RUBY.md` row by row; no equivalent → recorded gap. parity ∀ direction: technique in 1 build → ported | gap w/ candidate tool (V17). upstream asks filed on hit, repro from this repo, ⊥ employer | offer | private repo name (D28).
- C13: MIT, 1 `LICENSE` (D15). paradigm `d771b5a`, deviations: C5, C6.
- C14: non-goals: teams, round-robin, routing forms, payments, workflows, analytics in product (`analytics` node = side research, ⊥ product; owner, 2026-11-22), multi-tenant, mobile app, branding, production deploy.
- C15: `D<n>` = `SPEC-PROMPT.md` decision.
- C16: `rails/packs/<node>/README.md` readings (ids, codes, formats, edge cases) bind Phoenix & Go as law once frozen (T7); a build that cannot follow one → §B row + root reconcile.
- C17: verdict (owner, 2026-11-22, before any number): replace Rails ⇔ challenger ≥ 2× better on p95 | peak throughput in ≥ 2 of 3 scenarios, error rate ⊥ worse (at peak step ⊥ whole ladder; owner, 2026-11-29), open tooling gaps ≤ Rails'. else keep Rails; mixed → no clear answer. effort & defects reported, ⊥ decide.

## §I INTERFACES

same paths, form field names & element ids ∀ build. booker pages public; `/admin/*` owner only.

- http: GET `/` → list of active event types.
- http: GET `/:slug?week=YYYY-MM-DD&tz=Area/City` → slot page, 7 days from `week` (default today), times in `tz` (default `CALENDEX_TIME_ZONE`); each slot = `<button id="slot-<unix>">`.
- http: POST `/:slug/bookings` fields `start_at` (ISO 8601 UTC), `tz`, `name`, `email`, `answers[<q>]` → 303 `/b/:token` | 409 slot taken page | 422 invalid.
- http: GET `/b/:token` → confirmation; POST `/b/:token/cancel` → 303 `/b/:token`; GET `/b/:token/reschedule` → slot page; POST `/b/:token/reschedule` field `start_at` → 303 `/b/:token` | 409.
- http: GET `/login`, POST `/login` field `email` → same page whatever email; GET `/login/:token` → session, 303 `/admin`; POST `/logout`.
- http: `/admin`: bookings list · `/admin/availability` weekly ranges · `/admin/overrides` date overrides · `/admin/event_types` CRUD · `/admin/calendar` connect & disconnect.
- http: GET `/admin/calendar/connect` → 302 fake authorize; GET `/oauth/callback?code&state` → token exchange, 303 `/admin/calendar`.
- http: GET `/up` → 200 when DB reachable (bench readiness).
- ws: Phoenix only, LiveView socket `/live` on slot page (D32).
- mail: magic link · confirmation to booker & owner w/ `.ics` · cancel · reschedule · reminder 24 h before.
- env: `PORT`, `DATABASE_URL`, `SMTP_URL`, `CALENDEX_OWNER_EMAIL`, `CALENDEX_TIME_ZONE`, `CALENDEX_SECRET_KEY`, `GOOGLE_API_BASE`, `GOOGLE_OAUTH_BASE`, `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`.
- port: rails 3101 · phoenix 3102 · go 3103 · go-fiber 3104 · fake Google 3110 · Mailpit SMTP 1025, UI 8025 · PostgreSQL 5432.
- file: `fixtures/google/*.json` forged responses (`fixtures` §I).
- file: `bench/*.js` k6 scripts; `bench/results/<date>/` published numbers (`bench` §I).

## §V INVARIANTS

V1: ∀ build serves §I paths, field names & element ids byte-equal; `bench` scripts ⊥ branch per build. test: 1 shared HTTP contract suite (`bench/contract`) green ∀ build.
V2: ⊥ double booking: `bookings` has `EXCLUDE USING gist (tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&) WHERE (cancelled_at IS NULL)`, times UTC `timestamp` (`timestamptz - interval` ⊥ IMMUTABLE). insert | move first takes `pg_advisory_xact_lock(hashtext('calendex:booking:' \|\| d))` ∀ UTC date d its padded range touches, ascending (same SQL ∀ build, B8); `40P01` → retry ≤ 3 then 409, ⊥ 500. 50 concurrent POST same slot over real HTTP → exactly 1 × 303, 49 × 409 ∀ build.
V3: slot ∈ result ⇔ inside weekly availability ∪ added overrides, ∉ removed overrides, start ≥ now + min notice, start ≤ today + horizon, [start − buffer_before, end + buffer_after) ⊥ overlaps active booking | fake-Google busy interval. grid step = event duration, aligned to range start.
V4: times stored UTC; availability in `CALENDEX_TIME_ZONE`; shown in booker `tz`. DST: nonexistent local time skipped, ambiguous → first occurrence. tests ! cover spring-forward & fall-back in `Europe/Warsaw`.
V5: free/busy fetched from fake Google per slot page & per booking POST, ⊥ cached (C4). fake Google error | timeout (2 s per HTTP request, connect incl.; a 401 refresh adds ≤ 2 requests) on slot page → slots w/o external busy + notice; on booking POST → 503, ⊥ booking.
V6: booking & its notice job commit in 1 txn; then job inserts event at fake Google (Meet link), then sends confirmation to booker & owner. insert fails → ≤ 5 attempts, exponential backoff; still failing (any calendar error, malformed reply incl.) → confirmation w/o Meet link, owner notified. notice jobs of 1 booking run 1 at a time; event id stored only while booking active, else event deleted; delete of a gone event (404 | 410) = done; a retry repeats ⊥ step already done.
V7: `.ics`: METHOD:REQUEST, UID = booking id, ORGANIZER = owner; reschedule → same UID, SEQUENCE + 1 from the locked row (2 racing moves ⊥ same SEQUENCE); cancel → METHOD:CANCEL. calendar event updated | deleted to match.
V8: reminder job at start − 24 h to booker & owner, queued in the write's txn (1 per booking & SEQUENCE); ⊥ sent if cancelled | start passed | booking made < 24 h before start; reschedule moves it.
V9: booking & magic-link tokens ≥ 128 bit random, only SHA-256 stored (64 hex, unique). booking token valid until start, then 410; cancelled booking ⊥ moved, even by a request already running. magic link single use, 15 min, only for `CALENDEX_OWNER_EMAIL`; other email → same response, ⊥ mail.
V10: OAuth `state` = random, bound to session, checked on callback; refresh token encrypted at rest w/ `CALENDEX_SECRET_KEY` by stack's standard mechanism; expired access token → 1 refresh then retry.
V11: `/admin/*` ⊥ reachable w/o owner session; ∀ state-changing form CSRF-protected ∀ build; bad token → 403 ∀ build. `CALENDEX_SECRET_KEY` unset in prod → boot refused ∀ build. owner session expires 14 d after sign-in.
V12: product table & column names equal ∀ build (`bench` compares DBs); each build migrates own DB from empty to same shape. job-queue tables (Solid Queue, Oban, River) exempt.
V13: fake Google deterministic: same request → same bytes; added latency `FAKE_GOOGLE_LATENCY_MS` (tests 0, bench 50, stated in results).
V14: committed text ⊥ private names: paradigm `.private/denylist` rules, employer & offer names (D28, `paradigm/V37`).
V15: ∀ `SPEC.md` each § header once; markdownlint MD024 in gate refuses a duplicate.
V16: published result compares test suites ∀ build (`bench:V4`).
V17: `bench/parity.md` row ∀ check & test technique ∈ any build: per build ported \| gap; gap names candidate tool (existing | new-tool idea).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | dev shell, gate, fake Google, contract suite | T1, T2, T3, T4 | `nix develop` gives ∀ toolchain; hk gate green; fake Google serves ∀ fixture |
| M2 | Rails build, waves | T5, T6 | ∀ `rails/packs` node green; contract suite green on rails |
| M3 | reconcile & freeze root spec | T7 | root spec frozen commit tagged `spec-frozen` |
| M4 | Phoenix & Go builds, parallel waves | T8, T9 | ∀ node green; contract suite green on phoenix & go |
| M5 | benchmark, parity, verdict | T10, T11, T12, T13, T14, T15 | `bench/results/<date>/` published w/ verdict |
| M6 | 2nd Go web stack | T16 | contract suite green on go-fiber |
| M7 | cross-build drift fixed | T17, T19 | ∀ corpus & review finding fixed or recorded |
| M8 | analytics side research (owner, 2026-11-22) | T18 | 4 engines equal on tiny & 1m; `analytics/results/<date>/` timed |

id|status|task|cites
T1|x|nix dev shell: Ruby + Rails, Elixir + OTP, Go, Rust, PostgreSQL, Mailpit, k6, sherd, microlith, itok, hk|C1,C2,C3
T2|x|gate: `.pklith` → `hk.pkl`, name guard, mirror tests per build|V14,C12
T3|x|`fixtures`: fake Google server & forged JSON|C5,C6,V13
T4|x|`bench/contract`: shared HTTP contract suite from §I|V1
T5|x|`rails` scaffold: app shell, packwerk, gate rows from `docs/RUBY.md`|C1,C10
T6|x|`rails` waves: mail → auth → availability, calendar → slots → booking → reminder|C11
T7|x|reconcile root spec w/ Rails; freeze|C9,C11
T8|x|`phoenix` scaffold & waves, same order as T6|C1,C10,C11
T9|x|`go` scaffold & waves, same order as T6|C1,C10,C11
T10|x|k6 scenarios: slot page, single booking, 50-way race; LiveView join row|V1,V2
T11|x|runs: ≥ 5 per scenario per build, medians & spread, configs, machine, versions|C8
T12|.|parity table Ruby → Elixir → Go, gaps & upstream issues|C12
T13|x|verdict thresholds (open question 10) fixed before T11 results read|C17
T14|x|test-suite comparison table ∀ build → `bench/results/<date>/tests.md`|V16
T15|x|cross-language learnings → `bench/parity.md` after each build's waves; port back; file tool ideas|V17,C12
T16|x|2nd Go web stack: Fiber, shared core, contract green on go-fiber (owner, 2026-11-22)|C1,V1
T17|x|corpus findings (`corpus/README.md`): V6 txn, V9 cancel & digest, V11 403 & key, stale docs|V6,V9,V11
T18|~|`analytics`: same booking analytics by SQL, Go, PySpark, Go + Spark Connect; owner learns Spark & Go (owner, 2026-11-22)|V12,C14
T19|.|review findings 2026-11-29: V5 per request, V6 notice order & retries, V7 SEQUENCE, V8 reminder in txn, V11 session age|V5,V6,V7,V8,V11

## §B BUGS

id|date|cause|fix
B1|2026-11-22|spec-run node writer added 2nd `§N` to 6 nodes that became parents; mth & sherd passed, markdownlint MD024 caught it|V15
B5|2026-11-22|unescaped `\|` in `booking` §F owns cell split the row ∴ sherd saw ⊥ `booking` node in 3 hubs; `mth check` & `sherd validate` passed, `sherd check` advisory only|-
B6|2026-11-22|V2 index on `tstzrange(timestamptz - interval)` refused: not IMMUTABLE; ∴ UTC `timestamp` + `tsrange` (rails wave 6)|V2
B7|2026-11-22|racing overlapping inserts deadlock (`40P01`) in exclusion check ∴ 49 × 500 over HTTP; in-process race passed (pool serialised) (phoenix wave 12)|V2
B8|2026-11-22|exclusion-only + 40P01 retry: deadlock cycles cost 1 s each, retries exhaust the pool ∴ Go race 0 wins & 60 s timeouts in 2/7 runs, Phoenix race test flaked (bench smoke)|V2
