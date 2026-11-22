HISTORICAL INPUT. This file was the prompt for the first ck:spec run,
which landed SPEC.md and its node specs on 2026-11-22. They are the law
now; where they differ from this file, they win.

Paradigm: paradigm d771b5a (no tag yet), with the Ruby language page
(`docs/RUBY.md`) for the Rails build. There is no Elixir language page
yet; this repository is expected to write the first one. This file states
only the product and its deviations.

# calendex

A minimal, self-hosted scheduling page: one owner publishes a few kinds of
call, people pick a free slot, and both sides get the booking. Built twice
from one spec, first in Rails, then in Phoenix LiveView, and both builds
are published so they can be compared side by side.

# Problem and goals

The owner takes many short calls with recruiters and hiring teams. Hosted
schedulers solve this, but they are someone else's product, branded as
theirs, and they say nothing about how a stack behaves under load. The
owner wants:

- a working scheduler for real calls, live in the Rails build first
- the same product, rebuilt in Phoenix LiveView from the same spec, and
  brought to production parity, so it can replace the Rails build
- both builds open source, on the owner's own domain
- a published, reproducible comparison of the two: runtime performance
  (latency, throughput, memory under load), and agent effort and defects
  caught while building each one from the same spec
- the Elixir build doubles as public evidence of production Elixir work

The owner expects the Elixir build to be clearly faster. The comparison
must be built so it can disprove that, not only confirm it.

Branding comes later. Until then the UI is plain and functional.

# Naming

- `calendex`: calendar plus index. Short, says what it is, not a
  `-lith` name (local deviation: a product, not a fleet tool).
- Availability, 2026-11-22:
  - GitHub `pr0d1r2/calendex`: free
    (`gh repo view pr0d1r2/calendex` fails with "Could not resolve").
  - `gh search repos calendex`: 10 or more unrelated repositories, all
    with 0 stars; none is a scheduler in active use.
  - rubygems.org `calendex`: free (`/api/v1/gems/calendex.json` returns
    404).
  - hex.pm `calendex`: free (`/api/packages/calendex` returns 404).
- Rejected: any name built on a hosted scheduler's brand, to stay clear
  of its trademark.

# Survey (2026-11-22)

- cal.com (`calcom/cal.com`): the reference open source scheduler, 50,363
  stars, last push 2026-11-13. Recount with
  `gh repo view calcom/cal.com --json stargazerCount,licenseInfo,pushedAt`.
  It is a multi-tenant product with teams, routing and many integrations,
  far beyond what one owner needs. calendex copies its core flow, not its
  scope.
- The core flow every scheduler shares, and the scope of this repository:
  event types, weekly availability, slot computation against existing
  busy time, a public booking page, confirmation, cancel and reschedule
  links, calendar invites.

# Product sketch

Single owner. Nobody else signs up.

- Owner: signs in, edits weekly availability (per weekday, time ranges,
  in the owner's time zone), date overrides (a day off, extra hours),
  and event types (name, slug, duration, buffer before and after,
  minimum notice, booking horizon, location or video link, a few
  questions).
- Booker: opens `/<event-slug>`, sees free slots in their own time zone,
  picks one, gives name, email and answers, gets a confirmation page and
  an email with an `.ics` invite, plus cancel and reschedule links.
- Owner gets the same booking by email and in a bookings list.
- Slots exclude existing bookings and, if decided, the owner's busy time
  from an external calendar.
- No double booking, even under concurrent requests for the same slot.

# Config sketch

Environment only, the same names in both builds:

    CALENDEX_HOST=cal.example.com
    CALENDEX_OWNER_EMAIL=...
    CALENDEX_TIME_ZONE=Europe/Warsaw
    DATABASE_URL=...
    SMTP_URL=...

# Decisions, round 1 (2026-11-22): the owner's stated intent

1. Two builds of one product: Rails first, Phoenix LiveView second. Local.
2. Rails build: Rails 8 with Hotwire. Elixir build: Phoenix with
   LiveView, Ecto and Oban, in the same shape (server-rendered, one
   database, background jobs in the database). Local.
3. Minimal functionality only: enough to book real calls with
   recruiters. Local.
4. The Rails build goes to production first and books the owner's real
   calls. Local. Amended by decision 16: production is deferred.
5. The Elixir build reaches production parity with the Rails build and
   may replace it. Local. Amended by decision 16: parity is feature
   parity, checked locally.
6. Both builds are open source. Local.
7. Hosted on the owner's own domain. Local. Amended by decision 16:
   deferred.
8. No branding until both builds work; plain UI. Local.
9. Both builds are compared side by side and the comparison is
   published. Local.
10. The Elixir build is expected to feed a paradigm Elixir language
    page. Candidate.

# Decisions, round 2 (2026-11-22): gap round 1

11. One repository. The root `SPEC.md` holds the product law both
    builds obey; `rails/` and `phoenix/` are federated nodes with their
    own `SPEC.md`, and `bench/` holds the comparison. Closes open
    question 1. Local. Amended by decision 26: a `go/` node too.

12. Google Calendar is the owner's calendar of record. Both builds read
    busy time through the free/busy API before offering slots, and write
    each booking into it as an event with a Google Meet link, which the
    booker's invite carries. Recorded cassettes stand in for Google in
    tests and in the benchmark, so both builds see the same responses.
    Closes open questions 2 and 3. Local. Amended by decision 18: forged
    responses, not recorded. Amended by decision 31: OAuth against the
    fake server.

13. PostgreSQL for both builds, the same major version, so the
    benchmark compares the stacks and not the databases. Rails 8 jobs run
    on Solid Queue over the same PostgreSQL; Phoenix jobs run on Oban.
    Closes open question 4. Local.

14. The owner signs in with a magic link sent to `CALENDEX_OWNER_EMAIL`.
    No password is stored. Google OAuth serves the calendar only, never
    sign-in. Closes open question 5. Local.

# Decisions, round 3 (2026-11-22): gap round 2

15. Licence: MIT, one `LICENSE` at the root covering both builds and
    the benchmark. Closes open question 8. Local.

16. Scope is local: both builds run and are benchmarked on the owner's
    development machine. Production deployment is deferred, with no
    date; no server, domain or real mail provider is chosen now. The
    product scope stays as sketched. Closes open question 6. Amends
    decisions 4, 5 and 7. Local.

17. Simple enough to compare on one machine: both builds, PostgreSQL,
    the fake Google server (decision 18) and k6 run on the same
    hardware. Neither build adds a cache, a search engine or any service
    the other lacks; framework defaults only. A feature that one stack
    makes much harder than the other is cut, not worked around. Local.
    Amended by decision 33: production guidance, not raw defaults.

18. Google responses are forged, not recorded: no live Google account
    is used. One set of hand-written JSON fixtures in `fixtures/google/`
    covers free/busy, event insert with a Meet link, and error cases. A
    small fake Google server serves them over HTTP on localhost for
    development and the benchmark, so both builds pay for a real HTTP
    call; tests in each stack load the same files. Deviates from the
    Ruby page's recorded-cassette rule, because no real responses exist
    to record. Amends decision 12. Local.

19. Mail is delivered locally: Rails to letter_opener_web, Phoenix to
    the Swoosh local mailbox. No SMTP provider is chosen until
    deployment (decision 16). Local. Amended by decision 30: Mailpit
    for all three.

20. Comparison method: k6 drives the load, the same scripts for both
    builds. Scenarios: the slot page, a single booking, and 50 bookers
    racing for one slot (exactly one wins, both builds). Published per
    build: p50, p95 and p99 latency, sustained throughput, peak
    throughput within a p95 budget, memory, and error rate. Builds run
    one at a time on the same machine (decision 17), each scenario at
    least 5 times; the median and the spread are published with the
    machine model, OS and every tool version. Closes open question 7.
    Local.

21. Reminder: one email to the booker and the owner 24 hours before
    the call, sent by a background job (Solid Queue in Rails, Oban in
    Phoenix) and skipped when the booking was cancelled or was made less
    than 24 hours before the call. Closes open question 9. Local.

22. The research question: is Phoenix worth replacing Rails as the
    fleet's web stack, and what does it take for the fleet's workflow to
    support Elixir applications as it supports Rails ones? The Rails
    build is the model: Phoenix copies its product, its node layout and
    its gate. Both answers are published together: runtime numbers
    (decision 20), agent effort and defects per build, and tooling
    parity (decision 23). Local. Amended by decision 26: Go is asked
    the same question.

23. Tooling parity: the Phoenix gate copies the paradigm Ruby page
    (`docs/RUBY.md`) row by row. Each Ruby row gets an Elixir row, or a
    recorded gap saying why none exists (for example, Erlang `cover`
    measures lines only, so the branch-coverage floor has no
    equivalent). A row starts local in this repository and is filed
    upstream as an issue on the tool that owns it (pklith for gate rows,
    sherd for nodes, the fleet's mutation tool for mutation, paradigm for the Elixir
    page), as the Ruby rows were. The parity table is part of the
    published result. Feeds decision 10. Local. Amended by decision 24:
    pklith and paradigm are asked now.

24. Elixir tooling is asked for upstream now, not after the Phoenix
    gate is green: pklith#162 asks for an `elixir` catalog fragment,
    paradigm#50 asks for `docs/ELIXIR.md` and is labelled `hold` until
    the Phoenix node has a green gate, and the fleet's mutation tool gets an Elixir
    milestone in its own spec. sherd and xenolith are asked only when
    the Phoenix build hits their gap. Amends decision 23. Local.

25. Federation and waves, the same in both builds. Product nodes:
    `auth`, `availability`, `slots`, `booking`, `calendar` (fake
    Google), `mail`, `reminder`. Rails: each node is a packwerk pack,
    per `docs/RUBY.md`. Phoenix: each node is a Boundary boundary.
    sherd's split and wave verbs read Rust only, so splits are made by
    hand; if that costs more than the Ruby case, it is filed on sherd
    (decision 24). One worker per node in its own worktree; wave order
    from the dependency graph (`package.yml` in Rails, Boundary deps
    in Phoenix). Test databases per worker: parallel_tests in Rails,
    Ecto SQL Sandbox in Phoenix. All Rails waves run first, then
    reconciliation, then the Phoenix waves from the same root spec.
    Per wave and build, recorded for the comparison (decision 22):
    agent turns, gate refusals, defects found after green, wall time.
    Every wave ends in reconciliation, so a Phoenix deviation from the
    Rails model is recorded, not drifted into. Local. Amended by
    decision 27: Phoenix and Go waves run in parallel.

26. A third build in Go, in `go/`, from the same root spec, nodes and
    benchmark: chi for routing, templ with htmx for server-rendered
    pages, pgx with sqlc for PostgreSQL, River for background jobs in
    the same database. Go is a third common web stack, compared on the
    same terms; the research question (decision 22) now asks the same of
    Go as of Phoenix. Tooling parity follows decision 23 for Go too
    (a paradigm Go page, a pklith Go fragment, mutation in the fleet's mutation tool;
    `go test -cover` has no branch coverage either). Amends decisions
    11 and 22. Local.

27. Waves run in parallel across builds: the Rails waves come first,
    since Rails is the model, then the Phoenix and Go waves run side by
    side from the same root spec, one worker per node per build. Each
    build has its own nodes, so three builds of about 7 nodes each,
    plus `bench/` and `fixtures/`, test sherd at a scale and language
    mix it has not seen; that is a goal, not a risk. Amends decision 25.
    Local. Amended by decision 34: root spec frozen after Rails.

28. Upstream asks from this repository (sherd, pklith, xenolith,
    the fleet's mutation tool, paradigm and any other Rust tool) are filed when a build
    hits the gap, with a repro from this public repository. They name
    no employer, offer or private repository: a stack is justified only
    as a common web stack under comparison. They are filed from the
    owner's account, which cannot be anonymous. Local.

# Decisions, round 4 (2026-11-22): gap round 3

The owner chose decisions 30 to 33. Decisions 29 and 34 are the
agent's fixes for contradictions found in this round, and stand until
the owner amends them.

29. Go is carried through every decision written for two builds:
    "both builds" in decisions 1, 13, 15, 16, 17 and 20 means all three.
    Go jobs run on River (decisions 13 and 21). A Go node is a package
    tree `go/internal/<node>`, and node boundaries are enforced by
    go-arch-lint. Each Go test worker gets its own database cloned from
    a migrated template (decision 25). Amends decisions 1, 13, 15, 16,
    17, 20, 21 and 25. Local.

30. Mail goes over real SMTP to one local Mailpit server, the same in
    all three builds, so each pays the same mail cost. Amends decision
    19. Local.

31. The owner connects the calendar through a full OAuth flow against
    the fake Google server, which also serves forged authorize, token
    (code exchange and refresh) and revoke endpoints. Each build stores
    the refresh token and refreshes on expiry. The flow is tested, not
    benchmarked. Amends decisions 12 and 18. Local.

32. Every scenario measures the first HTTP page load in all three
    builds. For Phoenix, k6 also opens the LiveView websocket and joins
    (`phx_join`), and that time is reported on its own row, with
    memory per connected booker. Amends decision 20. Local.

33. Tuning: each build follows its framework's documented production
    guidance, sized to the machine's cores. Rails: production
    environment, YJIT on, Puma workers equal to cores, Rails 8 default
    threads. Phoenix: a `MIX_ENV=prod` release, default BEAM
    schedulers. Go: release build, `GOMAXPROCS` equal to cores. One
    PostgreSQL configuration for all three, database pools sized from
    the same rule. The benchmark machine is the owner's macOS machine,
    and the results say so. Every configuration is published with the
    numbers. Amends decision 17. Local.

34. Build order biases effort numbers: Rails is built first and its
    waves correct the root spec. The root spec is frozen after the
    Rails reconciliation; Phoenix and Go are built from that frozen
    spec with the same model and the same wave prompts, and any later
    change to the root spec is applied to all three and logged. The
    published result states the bias. Amends decision 27. Local.

# Non-goals

- Teams, round-robin, routing forms, payments, workflows, analytics.
- Multi-tenant sign-up.
- A native mobile app.
- Branding before parity.
- Production deployment, for now (decision 16).

# Prior art and rejected designs

- Run cal.com itself: rejected, it is far larger than needed and teaches
  nothing about either stack.
- Use a hosted scheduler: rejected, see Problem and goals.
- A hosted multi-tenant offer, or a paid service deploying the open
  source build to a customer's own server: considered 2026-11-22,
  rejected. calendex is research.

# Open questions

1. Layout. Closed by decision 11.
2. External calendar. Closed by decision 12.
3. Video link. Closed by decision 12.
4. Database. Closed by decision 13.
5. Owner sign-in. Closed by decision 14.
6. Hosting. Closed by decision 16: deferred.
7. Comparison method. Closed by decision 20.
8. Licence. Closed by decision 15.
9. Emails. Provider closed by decision 19, reminder by decision 21.
10. Verdict: which results mean "replace Rails with Phoenix", "replace
    Rails with Go", "keep Rails" or "no clear answer"? Thresholds on
    runtime numbers, agent effort, defects and tooling gaps. Does not
    block the spec run; must close before the comparison publishes.
