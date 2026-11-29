# SPEC

## §G GOAL

talk to fake Google: connect, free/busy, insert | update | delete event (`.:V5`, `.:V10`).

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|phoenix/lib/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: `/admin/calendar`, GET `/admin/calendar/connect`, GET `/oauth/callback` (`.:§I`).
- table: `calendar_credentials` (refresh_token encrypted, access_token, expires_at).
- fn: busy(range) → intervals | error; insert(booking) → event id & Meet link; update | delete(event id).

## §V INVARIANTS

V1: `state` checked per `.:V10`; mismatch → 400, ⊥ token stored.
V2: expired access token → 1 refresh then retry; 2nd 401 → error, ⊥ loop.
V3: 1 deadline 2 s ∀ request, all incl. (`.:V5`).
V4: ⊥ queue behind call in flight: `max_keep_alive_length` 0. test: 8 calls held at once.
V5: conns kept: `max_sessions` 1000. test: waves 8, 32, 32, 32 → ≤ 48 dials.
V6: delete 404 \| 410 → done; reply w/o event id → error (`.:V6`).
V7: ≤ 1 credential row (unique index).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | calendar node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|OAuth connect & disconnect|V1,V7
T2|x|free/busy & event client|V2,V3,V4,V5,V6

## §B BUGS

id|date|cause|fix
B1|2026-11-22|httpc queued ≤ 5 per busy conn ∴ slot p95 268 ms|V4
B2|2026-11-29|`max_sessions` 2 ∴ dial per call, ~15,700 TIME_WAIT|V5
B3|2026-11-29|httpc waits its manager w/o timeout; tests flaked at 2 s|V3; tests 60 s
B4|2026-11-29|2 stores in flight → 2 rows; stale renew raised|V7
B5|2026-11-29|delete 404 retried; reply w/o id kept|V6
