# SPEC

## §G GOAL

booker books, cancels, reschedules; no double booking (`.:V2`, `.:V5`, `.:V6`, `.:V9`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/slots|pure slot computation
sib|go/internal/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: GET `/`, GET `/:slug`, POST `/:slug/bookings`, `/b/:token`, cancel & reschedule, `/admin` list (`.:§I`).
- table: `bookings` (event_type_id, start_at, end_at, buffer_before, buffer_after, name, email, answers jsonb, tz, token_sha256, google_event_id, meet_url, cancelled_at, sequence) + `.:V2` exclusion constraint.
- job: insert event then confirm (`.:V6`).

## §V INVARIANTS

V1: exclusion violation → 409 page, ⊥ 500 (`.:V2`).
V2: booking POST re-reads busy & recomputes slot; slot ∉ result → 409.
V3: confirmation only after event-insert job, retries per `.:V6`.
V4: token after start → 410 (`.:V9`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | booking node | T1, T2, T3, T4, T5 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|slot page & booking POST|V1,V2
T2|x|event-insert job & confirmation|V3
T3|x|cancel & reschedule|V4
T4|x|admin bookings list|-
T5|.|drop the global advisory lock (root C4: no mechanism other builds lack); keep 40P01 retry ≤ 3 → 409; HTTP race still 1/49|V1

## §B BUGS

id|date|cause|fix
B1|2026-11-22|50-way race: overlapping inserts wait on each other in the `.:V2` exclusion check ∴ PG deadlock 40P01 → 49 × 500; ∴ advisory xact lock before insert \| move, 40P01 rerun ≤ 3 then 409|V1
