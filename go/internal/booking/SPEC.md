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

- http: GET `/` & `/:slug`, POST `/:slug/bookings`, `/b/:token`, cancel & reschedule, `/admin` list (`.:§I`).
- table: `bookings` (event_type_id, start/end_at, buffer_before/after, name, email, answers jsonb, tz, token_sha256, google_event_id, meet_url, cancelled_at, sequence) + `.:V2` exclusion constraint.
- job: insert event then confirm (`.:V6`).

## §V INVARIANTS

V1: exclusion violation → 409 page, ⊥ 500 (`.:V2`).
V2: booking POST re-reads busy & recomputes slot; slot ∉ result → 409.
V3: confirmation only after event-insert job, retries per `.:V6`.
V4: token after start → 410 (`.:V9`).
V5: `/:slug` ∈ `[a-z0-9-]+` ∀ stack.
V6: listeners run in the change's txn; error → rollback (`.:V8`).
V7: 2 racing moves → SEQUENCE 1, 2 (`.:V7`).
V8: notice & mail jobs of 1 booking: 1 at a time, queue order; earlier one unfinished → snooze (`.:V6`).
V9: retry ⊥ redoes a step: event kept at once, else deleted; 1 unique mail job per copy (`.:V6`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | booking node | T1-T6 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|slot page & booking POST|V1,V2
T2|x|event-insert job & confirmation|V3
T3|x|cancel & reschedule|V4
T4|x|admin bookings list|-
T5|x|drop global lock (`.:C4`, B2)|V1
T6|x|chi & Fiber handlers (owner 2026-11-22)|V5

## §B BUGS

id|date|cause|fix
B1|2026-11-22|40P01 in `.:V2` check → 500 ∴ retry ≤ 3 → 409|V1
B2|2026-11-22|B1 lock ⊥ other builds (`.:C4`) ∴ dropped|V1
B3|2026-11-22|root B8|day locks
B4|2026-11-29|listener after commit: reminder lost (review)|V6
B5|2026-11-29|notices raced; retries redid steps (review)|V8,V9
