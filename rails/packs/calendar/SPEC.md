# SPEC

## §G GOAL

talk to fake Google: connect, free/busy, insert | update | delete event (`.:V5`, `.:V10`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/slots|pure slot computation
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/reminder|24 h reminder scheduling & job

## §C CONSTRAINTS

- C1: disconnect = POST `/admin/calendar/disconnect` → 303 `/admin/calendar`; ids `calendar-connect` `calendar-disconnect-form`; callback behind owner session; ⊥ connected → busy ∅, event calls no-op.

## §I INTERFACES

- http: `/admin/calendar`, GET `/admin/calendar/connect`, GET `/oauth/callback` (`.:§I`).
- table: `calendar_credentials` (refresh_token encrypted, access_token, expires_at).
- fn: busy(range) → intervals | error; insert(booking) → event id & Meet link; update | delete(event id).

## §V INVARIANTS

V1: `state` checked per `.:V10`; mismatch → 400, ⊥ token stored.
V2: expired access token → 1 refresh then retry; 2nd 401 → error, ⊥ loop.
V3: 2 s per HTTP request, connect incl.; ⊥ resend (`.:V5`, README).
V4: client ⊥ needs test gems (`rspec-integration`).
V5: malformed reply → error; delete 404 \| 410 = done (`.:V6`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | calendar node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|OAuth connect & disconnect|V1
T2|x|free/busy & event client|V2,V3,V5

## §B BUGS

id|date|cause|fix
B1|2026-11-22|`net/http` unrequired, WebMock hid it ∴ NameError|V4
B2|2026-11-29|open, write, read 2 s each ∴ trickled call 3.26 s|V3
B3|2026-11-29|Net::HTTP resent timed-out DELETE|V3
B4|2026-11-29|bad reply → TypeError ∴ 500, ⊥ retry|V5
