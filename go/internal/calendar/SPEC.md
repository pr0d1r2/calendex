# SPEC

## §G GOAL

talk to fake Google: connect, free/busy, insert | update | delete event (`.:V5`, `.:V10`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/slots|pure slot computation
sib|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|go/internal/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: `/admin/calendar`, GET `/admin/calendar/connect`, GET `/oauth/callback` (`.:§I`).
- table: `calendar_credentials` (refresh_token encrypted, access_token, expires_at).
- fn: busy(range) → intervals | error; insert(booking) → event id & Meet link; update | delete(event id).

## §V INVARIANTS

V1: `state` checked per `.:V10`; mismatch → 400, ⊥ token stored.
V2: expired access token → 1 refresh then retry; 2nd 401 → error, ⊥ loop.
V3: timeout 2 s ∀ request (`.:V5`).
V4: 1 client ∀ call, ⊥ idle cap (README). test: 4 × 32 calls → ≤ 32 dials.
V5: `/oauth/callback` owner-only & state check same ∀ web stack.
V6: credential ⊥ opens \| reply malformed (incl. event w/o id) → ErrGoogle; delete 404 \| 410 = done (`.:V6`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | calendar node | T1, T2 | ∀ V green, coverage floor held |
| M6 | Fiber stack | T3 | V5 green |

id|status|task|cites
T1|x|OAuth connect & disconnect|V1
T2|x|free/busy & event client|V2,V3,V4
T3|x|neutral handlers, chi & Fiber|V1,V5

## §B BUGS

id|date|cause|fix
B1|2026-11-22|default transport: 2 idle conns/host ∴ dial per call, TIME_WAIT exhausts ports|V4
B2|2026-11-29|credential ⊥ opens → 500, job ⊥ confirms; gone event's delete retried|V6
