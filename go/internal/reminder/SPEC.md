# SPEC

## §G GOAL

reminder 24 h before start to booker & owner (`.:V8`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/reminder|24 h reminder scheduling & job
sib|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/slots|pure slot computation
sib|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job

## §I INTERFACES

- job: reminder(booking id) at start − 24 h.

## §V INVARIANTS

V1: ⊥ reminder for cancelled booking | booking made < 24 h before start | start passed.
V2: reschedule → old reminder void, new one at new start − 24 h.
V3: queued in the change's txn (booking listener, `.:V8`); 1 job per booking & SEQUENCE (River unique); 5 attempts.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | reminder node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|schedule & send|V1
T2|x|reschedule & cancel paths|V2

## §B BUGS

id|date|cause|fix
B1|2026-11-29|queued after commit: insert fails → 500 for a stored booking, reminder lost (review)|V3
