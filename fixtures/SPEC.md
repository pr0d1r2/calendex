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

## §C CONSTRAINTS

- C1: Rust crate `fake-google`, axum + tokio + serde_json; ⊥ other deps w/o §R row.
- C2: busy intervals in fixture = offsets from request `timeMin` ∴ valid any date.
- C3: failure modes chosen by request, ⊥ by randomness: access token `expired` → 401; event summary containing `[fail]` → 500; env `FAKE_GOOGLE_LATENCY_MS` adds fixed delay.

## §I INTERFACES

- http: POST `/calendar/v3/freeBusy` → busy list (`freebusy.json`).
- http: POST `/calendar/v3/calendars/primary/events?conferenceDataVersion=1` → event w/ `hangoutLink` (`event.json`).
- http: PATCH \| DELETE `/calendar/v3/calendars/primary/events/:id` → updated event \| 204.
- http: GET `/o/oauth2/v2/auth?client_id&redirect_uri&state` → 302 `redirect_uri?code=fake-code&state`.
- http: POST `/token` grant `authorization_code` \| `refresh_token` → `token.json`; POST `/revoke` → 200.
- file: `fixtures/google/{freebusy,event,token,error-401,error-500}.json`.

## §V INVARIANTS

V1: same request → same response bytes (fixed ids, fixed timestamps derived from request).
V2: ∀ §I path has test w/ fixture bytes; 401 & 500 paths tested.
V3: latency = `FAKE_GOOGLE_LATENCY_MS` ± 5 ms.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M1 | fake Google | T1, T2 | ∀ §I path green |

id|status|task|cites
T1|x|forged JSON fixtures|V1
T2|x|axum server & tests|V1,V2,V3

## §B BUGS

id|date|cause|fix
