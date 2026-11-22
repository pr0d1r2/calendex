# SPEC

## §G GOAL

send ∀ mail of `.:§I` over SMTP to Mailpit; build `.ics` (`.:V7`, `.:C7`).

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|phoenix/lib/reminder|24 h reminder scheduling & job

## §I INTERFACES

- fn: deliver(kind, booking | login) → SMTP to `SMTP_URL`.
- fn: ics(booking, method, sequence) → RFC 5545 text.

## §V INVARIANTS

V1: `.ics` per `.:V7`: UID = booking id, SEQUENCE, METHOD REQUEST | CANCEL; parses w/ stack's iCalendar reader in test.
V2: ∀ mail kind has test asserting recipient, subject & body tokens.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | mail node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|templates: magic link, confirmation, cancel, reschedule, reminder|V2
T2|x|`.ics` builder|V1

## §B BUGS

id|date|cause|fix
