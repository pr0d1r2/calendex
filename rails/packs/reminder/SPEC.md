# SPEC

## §G GOAL

reminder 24 h before start to booker & owner (`.:V8`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/reminder|24 h reminder scheduling & job
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/slots|pure slot computation
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job

## §C CONSTRAINTS

- C1: < 24 h = `start − 24 h` past when booked | rescheduled; stale job ⊥ mail via SEQUENCE (README).

## §I INTERFACES

- job: reminder(id, SEQUENCE, start) at start − 24 h, in write's txn.

## §V INVARIANTS

V1: ⊥ reminder for cancelled booking | booking made < 24 h before start.
V2: reschedule → old reminder void, new one at new start − 24 h.
V3: SEQUENCE & start from event, ⊥ re-read; start passed → ⊥ sent (`.:V8`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | reminder node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|schedule & send|V1,V3
T2|x|reschedule & cancel paths|V2

## §B BUGS

id|date|cause|fix
B1|2026-11-29|queued after commit ∴ listener raise lost it|§I
B2|2026-11-29|SEQUENCE re-read: 2 moves → 2 reminders|V3
