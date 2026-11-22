# SPEC

## §G GOAL

hub of rails product nodes; dependency graph below = wave order (`.:C10`, `.:C11`).

## §F FEDERATION

dir|owns|⊥owns|tokens
mail|SMTP delivery, mail templates, `.ics` builder|other nodes' tables & pages|-
auth|magic-link sign-in, owner session, CSRF, `/login`, `/logout`, admin guard|other nodes' tables & pages|-
availability|event types, weekly rules, date overrides, their admin pages|other nodes' tables & pages|-
calendar|OAuth connect, encrypted credentials, free/busy & event client for fake Google|other nodes' tables & pages|-
slots|pure slot computation|other nodes' tables & pages|-
booking|`bookings` table, booker pages, booking create \| cancel \| reschedule, admin bookings list, event-insert job|other nodes' tables & pages|-
reminder|24 h reminder scheduling & job|other nodes' tables & pages|-

## §N NAV

rel|path|lens
up|.|-
up|rails|rails build: Rails 8, Hotwire, Solid Queue
self|rails/packs|hub: 7 product nodes

## §C CONSTRAINTS

- C1: deps (node → may use): mail → -; auth → mail; availability → auth; calendar → auth; slots → availability; booking → auth, availability, slots, calendar, mail; reminder → booking, mail
- C2: graph acyclic; enforced by packwerk `package.yml`.

## §V INVARIANTS

V1: boundary tool config = C1 graph exactly.

## §T TASKS

| id | scope | tasks | done-when |
|----|-------|-------|-----------|
| M2 | hub config | T1 | V1 green |

id|status|task|cites
T1|x|boundary config from C1|V1

## §B BUGS

id|date|cause|fix
B1|2026-11-22|graph lacked booking → availability; booking page must fetch event type & rules to call slots (rails wave 6)|V1
B2|2026-11-22|graph lacked booking → auth; `/admin` bookings list subclasses the admin guard (rails wave 6)|V1
