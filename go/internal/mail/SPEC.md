# SPEC

## §G GOAL

send ∀ mail of `.:§I` over SMTP to Mailpit; build `.ics` (`.:V7`, `.:C7`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/slots|pure slot computation
sib|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|go/internal/reminder|24 h reminder scheduling & job

## §I INTERFACES

- fn: deliver(kind, booking | login) → SMTP to `SMTP_URL`.
- fn: ics(booking, method, sequence) → RFC 5545 text.

## §V INVARIANTS

V1: `.ics` per `.:V7`: UID = booking id, SEQUENCE, METHOD REQUEST | CANCEL; parses w/ stack's iCalendar reader in test.
V2: ∀ mail kind has test asserting recipient, subject & body tokens.
V3: 1 send per copy (booker \| owner); owner's "No Google Meet link" only when the insert failed (`.:V6`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | mail node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|templates: magic link, confirmation, cancel, reschedule, reminder|V2
T2|x|`.ics` builder|V1

## §B BUGS

id|date|cause|fix
B1|2026-11-29|both copies 1 call: owner's fails → retry resends booker's; no calendar → "No Google Meet link" (review)|V3
