# SPEC

## §G GOAL

owner-only sign-in by magic link (`.:V9`, `.:V11`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/slots|pure slot computation
sib|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|go/internal/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: GET \| POST `/login`, GET `/login/:token`, POST `/logout` (`.:§I`).
- table: `login_tokens` (token_sha256, expires_at, used_at).

## §V INVARIANTS

V1: token per `.:V9`: 128-bit, SHA-256 stored, single use, 15 min; other email → same page, ⊥ mail.
V2: ∀ `/admin/*` w/o session → 303 `/login` (`.:V11`).
V3: `Gate` decides session, cross-origin, CSRF & admin guard once ∀ web stack; chi & Fiber only carry cookie & reply.
V4: owner session ends 14 d after sign-in (`iat` in the signed cookie, `.:V11`); prod cookie `Secure`; magic-link job 5 attempts.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | auth node | T1, T2 | ∀ V green, coverage floor held |
| M6 | Fiber stack | T3 | V3 green |

id|status|task|cites
T1|x|magic link issue & redeem|V1
T2|x|admin guard & CSRF|V2
T3|x|neutral handlers & `Gate` for chi & Fiber (owner, 2026-11-22)|V2,V3

## §B BUGS

id|date|cause|fix
B1|2026-11-29|session ⊥ expiry, prod cookie ⊥ Secure (review)|V4
