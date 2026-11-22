# SPEC

## §G GOAL

owner edits event types, weekly availability & overrides in `CALENDEX_TIME_ZONE` (`.:V3`, `.:V4`).

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/slots|pure slot computation
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/reminder|24 h reminder scheduling & job

## §C CONSTRAINTS

- C1: weekday 0 Sun..6 Sat; times `time` wall-clock, zone = `CALENDEX_TIME_ZONE` (⊥ zone column); ranges ⊥ overlap (same weekday | date & kind); slug ⊥ `admin b login logout oauth up assets rails`; questions `[{key,label,required}]`; rules() overrides today..today + horizon. rest: README.

## §I INTERFACES

- http: `/admin/event_types`, `/admin/availability`, `/admin/overrides` (`.:§I`).
- table: `event_types` (slug, name, duration_min, buffer_before_min, buffer_after_min, min_notice_min, horizon_days, questions jsonb, active), `availability_rules` (weekday, start_time, end_time), `date_overrides` (date, start_time, end_time, kind add\|remove).
- fn: rules(event_type) → rules & overrides for `slots`.

## §V INVARIANTS

V1: slug unique, `[a-z0-9-]+`; duration ∈ 5..480 min; ranges start < end.
V2: local times stored as wall-clock + zone, ⊥ pre-converted to UTC (`.:V4`).

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | availability node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|event types CRUD|V1
T2|x|weekly rules & overrides|V1,V2

## §B BUGS

id|date|cause|fix
