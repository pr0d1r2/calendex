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
V3: timeout 2 s ∀ call (`.:V5`).
V4: 1 client ∀ call (API & OAuth); ⊥ idle cap → conns reused, pool = peak concurrent calls (⊥ `.:C8` size bounds it; README). test: 4 × 32 concurrent calls → ≤ 32 dials.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | calendar node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|OAuth connect & disconnect|V1
T2|x|free/busy & event client|V2,V3,V4

## §B BUGS

id|date|cause|fix
B1|2026-11-22|default transport keeps 2 idle conns/host ∴ ~1 dial per call, TIME_WAIT fills ephemeral ports, slot page ⊥ CPU-bound (bench 2026-11-22 ceiling)|V4
