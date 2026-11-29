# SPEC

## §G GOAL

booker books, cancels, reschedules; no double booking (`.:V2`, `.:V5`, `.:V6`, `.:V9`).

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

- http: GET `/`, GET `/:slug`, POST `/:slug/bookings`, `/b/:token`, cancel & reschedule, `/admin` list (`.:§I`).
- table: `bookings` (columns: `phoenix/priv/repo/structure.sql`) + `.:V2` exclusion constraint.
- job: insert event then confirm (`.:V6`).

## §V INVARIANTS

V1: exclusion violation → 409 page, ⊥ 500 (`.:V2`).
V2: booking POST re-reads busy & recomputes slot; slot ∉ result → 409.
V3: confirmation only after event-insert job, retries per `.:V6`.
V4: token after start → 410 (`.:V9`).
V5: confirmation retry ⊥ 2nd event insert (Go parity).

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
B1|2026-11-22|`.:V2` constraint: insert waits on open txn w/ overlapping row ∴ async sandbox tests same time deadlock|factory: 1 day per test process
B2|2026-11-22|HTTP race 1 × 303, 49 × 500: overlapping inserts wait on each other ∴ PG 40P01, unmapped; gate green|`Commit.run` retries txn, then 409 (V1)
B3|2026-11-22|root B8|day locks
B4|2026-11-29|mail error after insert → Oban reruns job → 2nd event|skip insert if event id (V5)
