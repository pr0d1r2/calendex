# SPEC

## §G GOAL

pure fn: rules + overrides + busy intervals + now → slots (`.:V3`, `.:V4`); ⊥ DB, ⊥ HTTP.

## §N NAV

rel|path|lens
up|.|-
up|phoenix|phoenix build: Phoenix LiveView, Ecto, Oban
up|phoenix/lib|hub: 7 product nodes
self|phoenix/lib/slots|pure slot computation
sib|phoenix/lib/mail|SMTP delivery, mail templates, `.ics` builder
sib|phoenix/lib/auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard
sib|phoenix/lib/availability|event types, weekly rules, date overrides, their admin pages
sib|phoenix/lib/calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google
sib|phoenix/lib/booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job
sib|phoenix/lib/reminder|24 h reminder scheduling & job

## §I INTERFACES

- fn: compute(event_type, rules, overrides, busy, now, range, tz) → [slot start UTC].

## §V INVARIANTS

V1: `.:V3` holds ∀ table-driven case.
V2: DST: spring-forward & fall-back `Europe/Warsaw` cases (`.:V4`).
V3: same inputs → same output ∀ build: shared cases in `fixtures/slots/*.json`.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M4 | slots node | T1, T2 | ∀ V green, coverage floor held |

id|status|task|cites
T1|x|compute & table tests|V1,V3
T2|x|DST cases|V2

## §B BUGS

id|date|cause|fix
