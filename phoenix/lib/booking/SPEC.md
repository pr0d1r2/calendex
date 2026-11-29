# SPEC

## §G GOAL

booker books, cancels, reschedules; ⊥ double booking (`.:V2`).

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: `/`, `/:slug`, `/:slug/bookings`, `/b/:token` + cancel, reschedule, `/admin` (`.:§I`).
- table: `bookings` (`priv/repo/structure.sql`) + `.:V2` exclusion.
- job: insert event then confirm (`.:V6`).

## §V INVARIANTS

V1: exclusion violation → 409, ⊥ 500 (`.:V2`).
V2: POST re-reads busy; slot ∉ result → 409.
V3: mail after event insert; retries per `.:V6`.
V4: token after start → 410 (`.:V9`).
V5: confirmation retry ⊥ 2nd event (Go parity).
V6: cancelled ⊥ moved, even mid-request → 303 (`.:V9`).
V7: digest 64 hex, unique (`.:V9`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | booking node | T1, T2, T3, T4 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|slot page & booking POST|V1,V2
T2|x|event-insert job & confirmation|V3
T3|x|cancel & reschedule|V4
T4|x|admin bookings list|-

## §B BUGS

id|date|cause|fix
B1|2026-11-22|async sandbox tests deadlock on `.:V2`|day per test
B2|2026-11-22|race: 40P01 → 500|retry, then 409 (V1)
B3|2026-11-22|root B8|day locks
B4|2026-11-29|mail error → rerun → 2nd event|skip if event id (V5)
B5|2026-11-29|move by id ∴ cancelled moved|lock row if active (V6)
B6|2026-11-29|digest only required|length, hex, unique (V7)
