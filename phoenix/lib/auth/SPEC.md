# SPEC

## §G GOAL

owner-only sign-in by magic link (`.:V9`, `.:V11`).

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|phoenix/lib/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: GET \| POST `/login`, GET `/login/:token`, POST `/logout` (`.:§I`).
- table: `login_tokens` (token_sha256, expires_at, used_at).

## §V INVARIANTS

V1: token per `.:V9`: 128-bit, SHA-256 stored, single use, 15 min; other email → same page, ⊥ mail.
V2: ∀ `/admin/*` w/o session → 303 `/login` (`.:V11`).
V3: session holds sign-in time; ≥ 14 d → ⊥ owner (`.:V11`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | auth node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|magic link issue & redeem|V1
T2|x|admin guard & CSRF|V2,V3

## §B BUGS

id|date|cause|fix
B1|2026-11-22|Boundary refused `CalendexWeb.Router` naming node controllers ∴ router = own top-level boundary, `deps` explicit, only inbound refs unchecked (endpoint & verified routes would close a cycle); route dispatch itself is runtime, unseen by Boundary|-
B2|2026-11-29|owner flag w/o age|V3
