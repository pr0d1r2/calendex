# SPEC

## §G GOAL

pure fn: rules + overrides + busy intervals + now → slots (`.:V3`, `.:V4`); ⊥ DB, ⊥ HTTP.

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
up|rails/packs|hub: 7 product nodes
self|rails/packs/slots|pure slot computation
sib|rails/packs/mail|SMTP delivery, mail templates, `.ics` builder
sib|rails/packs/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|rails/packs/availability|event types, weekly rules, date overrides, their admin pages
sib|rails/packs/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|rails/packs/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|rails/packs/reminder|24 h reminder scheduling & job

## §C CONSTRAINTS

- C1: range = booker-tz dates, both ends in; rules ∪ add merged, grid & fit & remove wall-clock in owner zone; busy UTC, caller pads bookings by own buffers (`.:V2`); horizon = owner date ≤ today + days. rest: README.

## §I INTERFACES

- fn: compute(event_type, rules, overrides, busy, now, range, tz) → [slot start UTC].

## §V INVARIANTS

V1: `.:V3` holds ∀ table-driven case.
V2: DST: spring-forward & fall-back `Europe/Warsaw` cases (`.:V4`).
V3: same inputs → same output ∀ build: shared cases in `fixtures/slots/*.json`.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | slots node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|compute & table tests|V1,V3
T2|x|DST cases|V2

## §B BUGS

id|date|cause|fix
