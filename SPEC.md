# SPEC

## §G GOAL

`calendex` — minimal self-hosted scheduler, 1 owner: event types, weekly availability, free slots, booking, invites, cancel, reschedule, reminder. built 3× from this spec (Rails 8, Phoenix LiveView, Go) on 1 machine ∴ answer: replace Rails w/ Phoenix | Go? runtime numbers + agent effort + defects + fleet tooling parity (D22, D26).

## §C CONSTRAINTS

- C1: builds (D2, D13, D26, D29): `rails` = Rails 8, Hotwire, Solid Queue · `phoenix` = Phoenix LiveView, Ecto, Oban · `go` = chi, templ + htmx, pgx + sqlc, River. ∀ build server-rendered, 1 PostgreSQL DB, jobs in that DB.
- C2: PostgreSQL same major ∀ build, 1 local server; DB per build & per test worker (D13, D25, D29).
- C3: local only: owner's macOS dev machine. ⊥ deploy, ⊥ domain, ⊥ real mail provider, ⊥ live Google account (D16, D18).
- C4: simplicity (D17): ⊥ cache, search engine | service 1 build lacks. feature much harder in 1 stack → cut, ⊥ worked around.
- C5: Google forged (D18, D31): `fixtures` fake server on localhost serves calendar API (free/busy, event insert w/ Meet link) & OAuth (authorize, token, refresh, revoke) from `fixtures/google/*.json`. ∀ build real HTTP to it; tests ∀ build load same JSON. deviation from paradigm `docs/RUBY.md` recorded-cassette rule: no real responses exist.
- C6: fake server in Rust: neutral to 3 compared stacks, fleet language.
- C7: mail = SMTP → 1 local Mailpit ∀ build (D30).
- C8: tuning = framework production guidance sized to cores (D33): Rails prod env, YJIT, Puma workers = cores, Rails 8 default threads · Phoenix `MIX_ENV=prod` release, default schedulers · Go release build, `GOMAXPROCS` = cores. 1 PostgreSQL config; DB pool per process = threads | schedulers | `GOMAXPROCS`. configs published w/ numbers.
- C9: product law lives here; build nodes implement & cite `.:Vn`, ⊥ restate. build deviation = §B row in build node + root reconcile (D25, D34).
- C10: federation = sherd DAG. product nodes, same names ∀ build: `auth`, `mail`, `availability`, `calendar`, `slots`, `booking`, `reminder` under hub `rails/packs` (packwerk pack), `phoenix/lib` (Boundary), `go/internal` (go-arch-lint) (D25, D29). splits by hand: sherd code verbs read Rust only.
- C11: waves (D25, D27, D34): Rails first; root spec frozen after Rails reconcile; then Phoenix & Go parallel, 1 worker per node per build, own worktree; same model & wave prompts ∀ build. per wave & build record: agent turns, gate refusals, defects after green, wall time → `bench/effort.md`.
- C12: tooling parity (D23, D24, D26): Phoenix & Go gates copy paradigm `docs/RUBY.md` row by row; no equivalent → recorded gap. upstream asks filed on hit, repro from this repo, ⊥ employer | offer | private repo name (D28).
- C13: MIT, 1 `LICENSE` (D15). paradigm `d771b5a`, deviations: C5, C6.
- C14: non-goals: teams, round-robin, routing forms, payments, workflows, analytics, multi-tenant, mobile app, branding, production deploy.
- C15: prompt decisions cited `D<n>` (`SPEC-PROMPT.md`, HISTORICAL).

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
- port: rails 3101 · phoenix 3102 · go 3103 · fake Google 3110 · Mailpit SMTP 1025, UI 8025 · PostgreSQL 5432.
- file: `fixtures/google/*.json` forged responses (`fixtures` §I).
- file: `bench/*.js` k6 scripts; `bench/results/<date>/` published numbers (`bench` §I).
