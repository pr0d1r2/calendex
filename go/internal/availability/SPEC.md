# SPEC

## §G GOAL

owner edits event types, weekly availability & overrides in `CALENDEX_TIME_ZONE` (`.:V3`, `.:V4`).

## §N NAV

rel|path|lens
up|.|-
up|go|go build: chi, templ + htmx, pgx + sqlc, River
up|go/internal|hub: 7 product nodes
self|go/internal/availability|event types, weekly rules, date overrides, their admin pages
sib|go/internal/mail|SMTP delivery, mail templates, `.ics` builder
sib|go/internal/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|go/internal/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|go/internal/slots|pure slot computation
sib|go/internal/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|go/internal/reminder|24 h reminder scheduling & job

## §I INTERFACES

- http: `/admin/event_types`, `/admin/availability`, `/admin/overrides` (`.:§I`).
- table: `event_types` (slug, name, duration_min, buffer_before_min, buffer_after_min, min_notice_min, horizon_days, questions jsonb, active), `availability_rules` (weekday, start_time, end_time), `date_overrides` (date, start_time, end_time, kind add\|remove).
- fn: rules(event_type) → rules & overrides for `slots`.

## §V INVARIANTS

V1: slug unique, `[a-z0-9-]+`; duration ∈ 5..480 min; ranges start < end.
V2: local times stored as wall-clock + zone, ⊥ pre-converted to UTC (`.:V4`).
V3: POST `_method` → PATCH \| PUT \| DELETE only under its 3 prefixes, before routing, ∀ web stack.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | availability node | T1, T2, T3 | ∀ V green, coverage floor held |
| M6 | Fiber stack | T4 | V3 green |

id|status|task|cites
T1|x|event types CRUD|V1
T2|x|weekly rules & overrides|V1,V2
T3|x|load `fixtures/questions/keys.json`; full I18n letter table from `fixtures/questions/transliterate.json`|V1
T4|.|neutral handlers & route table for chi & Fiber (owner, 2026-11-22)|V3

## §B BUGS

id|date|cause|fix
