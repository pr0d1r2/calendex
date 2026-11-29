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

- C1: form `booking-form`, slot = submit `start_at`; token ✗ → 404; job args & rest: README.

## §I INTERFACES

- http: booker pages, cancel, reschedule, `/admin` list (`.:§I`).
- table: `bookings` (`rails/db/schema.rb`) + `.:V2` constraint.
- job: NoticeJob (V3).

## §V INVARIANTS

V1: 23P01 ∨ 40P01 × 3 → 409, ⊥ 500 (`.:V2`).
V2: POST re-reads busy, recomputes slot; ∉ → 409.
V3: write & NoticeJob 1 txn; rest per `.:V6`.
V4: token after start → 410; cancelled ⊥ moved, even mid-request → 303 (`.:V9`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | booking node | T1-T4 | ∀ V green, coverage held |

id|status|task|cites
T1|x|slot page & booking POST|V1,V2
T2|x|notice job|V3
T3|x|cancel & reschedule|V4
T4|x|admin bookings list|-

## §B BUGS

id|date|cause|fix
B1|2026-11-22|.:V2 tstzrange ⊥ IMMUTABLE in EXCLUDE|tsrange on UTC (V2)
B2|2026-11-22|HTTP race: 40P01 → 500|retry ≤ 3 → 409 (V1)
B3|2026-11-22|root B8|day locks
B4|2026-11-29|spec flake: void-type lookup mid-locks|skip SCHEMA
B5|2026-11-29|move by id moved cancelled|`cancelled_at IS NULL` (V4)
B6|2026-11-29|job after commit|in txn (V3)
B7|2026-11-29|notice jobs raced; retry re-inserted|V3
B8|2026-11-29|events after commit (reminder B1)|in txn
B9|2026-11-29|email checked before trim|trim first
B10|2026-11-29|admin today in UTC|owner zone (`.:V4`)
