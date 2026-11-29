# SPEC

## §G GOAL

send ∀ mail of `.:§I` over SMTP to Mailpit; build `.ics` (`.:V7`, `.:C7`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/slots|pure slot computation
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/reminder|24 h reminder scheduling & job

## §I INTERFACES

- fn: deliver(kind, booking | login, to) → SMTP to `SMTP_URL`.
- fn: ics(booking, method, sequence) → RFC 5545 text.

## §V INVARIANTS

V1: `.ics` per `.:V7`: UID = booking id, SEQUENCE, METHOD REQUEST | CANCEL; parses w/ stack's iCalendar reader in test.
V2: ∀ mail kind has test asserting recipient, subject & body tokens.
V3: 1 message per named recipient ∴ retry ⊥ resends a sent copy (`.:V6`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | mail node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|templates: magic link, confirmation, cancel, reschedule, reminder|V2
T2|x|`.ics` builder|V1

## §B BUGS

id|date|cause|fix
B1|2026-11-29|SMTP error after insert: job failed, ⊥ mail; retry would resend booker copy|V3
