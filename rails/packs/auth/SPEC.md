# SPEC

## §G GOAL

owner-only sign-in by magic link (`.:V9`, `.:V11`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/slots|pure slot computation
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/reminder|24 h reminder scheduling & job

## §C CONSTRAINTS

- C1: POST `/login` → 303 `/login` ∀ email, job mails; link host `localhost:$PORT`; bad link → 410; ids `login-form` `email` `logout-form`.

## §I INTERFACES

- http: GET \| POST `/login`, GET `/login/:token`, POST `/logout` (`.:§I`).
- table: `login_tokens` (token_sha256, expires_at, used_at).

## §V INVARIANTS

V1: token per `.:V9`: 128-bit, SHA-256 stored, single use, 15 min; other email → same page, ⊥ mail.
V2: ∀ `/admin/*` w/o session → 303 `/login` (`.:V11`).
V3: bad CSRF token → 403; prod w/o `CALENDEX_SECRET_KEY` → boot refused (`.:V11`).
V4: session holds sign-in time; server refuses it 14 d on (`.:V11`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | auth node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|magic link issue & redeem|V1
T2|x|admin guard & CSRF|V2,V4

## §B BUGS

id|date|cause|fix
B1|2026-11-29|CSRF refusal = Rails default 422, other builds 403|`rescue_responses` → 403 (V3)
B2|2026-11-29|session ⊥ expiry: a copied cookie stayed owner|V4
