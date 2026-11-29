# SPEC

## §G GOAL

reminder 24 h before start to booker & owner (`.:V8`).

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/reminder|24 h reminder scheduling & job
sib|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job

## §I INTERFACES

- job: reminder(id, SEQUENCE) at start − 24 h, queued in write's txn.

## §V INVARIANTS

V1: ⊥ reminder for cancelled booking \| booking made < 24 h before start \| start passed.
V2: reschedule → old reminder void, new one at new start − 24 h.
V3: 1 job per booking & SEQUENCE (`.:V8`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | reminder node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|schedule & send|V1
T2|x|reschedule & cancel paths|V2,V3

## §B BUGS

id|date|cause|fix
B1|2026-11-29|queued after commit; error logged, lost|V3
