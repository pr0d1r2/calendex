# SPEC

## §G GOAL

fake Google on `localhost:3110`: forged Calendar API & OAuth from `fixtures/google/*.json` ∴ ∀ build pays real HTTP, sees same bytes (`.:C5`, `.:V13`).

## §N NAV

rel|path|lens
up|.|-
self|fixtures|fake Google server (Rust) & forged JSON in `fixtures/google/`
sib|nix|flake, dev shell, pinned toolchains, local services (PostgreSQL, Mailpit, fake Google) via process-compose
sib|scripts|gate: `.pklith`, rendered `hk.pkl`, name guard, mirror-test checks, effort recorder
sib|bench|k6 scripts, shared contract suite, seed data, results & effort log
sib|rails|rails build: Rails 8, Hotwire, Solid Queue
sib|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
sib|go|go build: chi, templ + htmx, pgx + sqlc, River
sib|corpus|feature corpus ∀ build
sib|analytics|side research: booking analytics in SQL, Go, PySpark, Spark Connect

## §C CONSTRAINTS

- C1: Rust crate `fake-google`, axum + tokio + serde_json; ⊥ other deps w/o §R row.
- C2: busy = `freebusy.json` week (UTC Mon 00:00) repeated, clipped to window.
- C3: failure by request, ⊥ random: token missing \| bad \| `expired` → 401; summary ∋ `[fail]` → 500; `FAKE_GOOGLE_LATENCY_MS` delay.
- C4: known differences from Google: `fixtures/README.md`.

## §I INTERFACES

- http: POST `/calendar/v3/freeBusy` → busy list (`freebusy.json`).
- http: POST `/calendar/v3/calendars/primary/events?conferenceDataVersion=1` → `event.json` w/ `hangoutLink`.
- http: PATCH \| DELETE `/calendar/v3/calendars/primary/events/:id` → updated event \| 204.
- http: GET `/o/oauth2/v2/auth` → 302 `redirect_uri?code=fake-code&state`; `login_hint=expired` → `fake-code-expired`.
- http: POST `/token` (code \| refresh) → `token.json`; `fake-code-expired` → token `expired`; POST `/revoke` → 200.
- file: `fixtures/google/{freebusy,event,token,error-401,error-500}.json`.
- file: `slots/*.json` slot cases (`.:V3`), `questions/*.json`: ∀ build's tests read, ⊥ fake.

## §V INVARIANTS

V1: same request → same bytes (ids, timestamps from request).
V2: ∀ §I path tested w/ fixture bytes, incl. 401 & 500.
V3: latency = `FAKE_GOOGLE_LATENCY_MS` ± 5 ms.
V4: busy ⊥ depends on window.
V5: whole request body read before ∀ response, 404 incl. ∴ close ⊥ RST.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | fake Google | T1, T2, T3, T4 | ∀ §I path green |

id|status|task|cites
T1|x|forged JSON fixtures|V1
T2|x|axum server & tests|V1,V2,V3
T3|x|weekly busy, 401s, expired code|C2,C3,V4
T4|x|flaky: `revoke_is_200` reset once in `hk check --all`|V2,V5

## §B BUGS

id|date|cause|fix
B1|2026-11-22|busy from `timeMin` ∴ window-dependent|V4
B2|2026-11-29|`/revoke` & 404 answer w/o reading body; `Connection: close` → close over unread bytes → RST, client loses 200|V5
B3|2026-11-29|`freebusy.json` parsed per call|V1
