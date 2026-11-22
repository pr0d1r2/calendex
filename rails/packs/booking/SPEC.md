# SPEC

## §G GOAL

booker books, cancels, reschedules; no double booking (`.:V2`, `.:V5`, `.:V6`, `.:V9`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/slots|pure slot computation
sib|rails/packs/reminder|24 h reminder scheduling & job

## §C CONSTRAINTS

- C1: form `booking-form`, slot = submit `start_at`; token ✗ → 404, started → 410, cancelled → reschedule 303; `NoticeJob(id, kind, sealed token)`; README.

## §I INTERFACES

- http: GET `/`, GET `/:slug`, POST `/:slug/bookings`, `/b/:token`, cancel & reschedule, `/admin` list (`.:§I`).
- table: `bookings` (event_type_id, start/end_at, buffer_before/after, name, email, answers jsonb, tz, token_sha256, google_event_id, meet_url, cancelled_at, sequence) + `.:V2` exclusion constraint.
- job: insert event, confirm (`.:V6`).

## §V INVARIANTS

V1: exclusion violation ∨ 40P01 × 3 → 409, ⊥ 500 (`.:V2`).
V2: booking POST re-reads busy & recomputes slot; slot ∉ result → 409.
V3: confirmation only after event-insert job, retries per `.:V6`.
V4: token after start → 410 (`.:V9`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | booking node | T1, T2, T3, T4 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|slot page & booking POST|V1,V2
T2|x|event-insert job & confirmation|V3
T3|x|cancel & reschedule|V4
T4|x|admin bookings list|-

## §B BUGS

id|date|cause|fix
B1|2026-11-22|`.:V2` `tstzrange(timestamptz - interval)` STABLE, PG refuses EXCLUDE|UTC `timestamp` + `tsrange` (V2)
B2|2026-11-22|HTTP race 49 × 500: 40P01 in exclusion check|retry ≤ 3 → 409 (V1)
