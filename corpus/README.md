# Feature corpus

One scheduler is built four times from one root `SPEC.md`: `rails`
(Rails 8, Hotwire, Solid Queue), `phoenix` (Phoenix LiveView, Ecto, Oban),
`go` (chi, templ + htmx, pgx + sqlc, River) and `go-fiber` (the same Go
module with Fiber v3 on fasthttp in place of chi). This directory puts
each product feature side by side across the four, written for a Rails
developer learning the other stacks.

Every page has the same five parts: what the feature does (with root SPEC
ids), a side-by-side table of mechanisms with file paths and symbols, a
"Rails → stack" mapping with short verbatim excerpts, what differs and
why (with the bugs each build recorded), and exercises. The gate checks
that every cited path still exists (`corpus:V1`).

## Pages

Read in this order: the request path first, then the data it touches,
then the work that happens after the response.

| page | covers | root ids |
|---|---|---|
| [web-stack.md](web-stack.md) | routing, rendering (Turbo, LiveView, templ + htmx), middleware, chi vs Fiber | C1, C8, V1 |
| [schema-and-data.md](schema-and-data.md) | migrations, schema files, Active Record vs Ecto vs sqlc + pgx, pools | V12 |
| [auth.md](auth.md) | magic link, owner session, CSRF, admin guard | V9, V11 |
| [tokens-and-secrets.md](tokens-and-secrets.md) | random tokens, SHA-256 storage, keys, config | V9, V10 |
| [availability.md](availability.md) | event types, weekly rules, overrides, admin forms | V3, V4 |
| [slots.md](slots.md) | pure slot computation, time zones, DST, shared fixtures | V3, V4 |
| [booking.md](booking.md) | create, cancel, reschedule, no double booking, the race | V2, V5, V6, V9 |
| [calendar.md](calendar.md) | OAuth, encrypted refresh token, HTTP client to fake Google | V5, V10 |
| [jobs-and-reminders.md](jobs-and-reminders.md) | event-insert job, confirmation, 24 h reminder, Solid Queue vs Oban vs River | V6, V8 |
| [mail-and-ics.md](mail-and-ics.md) | SMTP, templates, `.ics` builder | V7 |
| [analytics.md](analytics.md) | side research, not product: the same booking reports in SQL, Go, PySpark and Go + Spark Connect | V12, C14, T18 |

## What writing it found (2026-11-29)

Reading four builds side by side shows where they drift. Fixed findings
link their bug row; open ones are candidates for a later wave.

| finding | builds | status |
|---|---|---|
| mail failure after the event insert: the job retry inserted a second event | phoenix | fixed, phoenix booking B4 |
| reschedule of a booking cancelled mid-request still moves it (only Go has `AND cancelled_at IS NULL`) | rails, phoenix | fixed, rails booking B5, phoenix booking B5 |
| confirmation job enqueued after commit, so a crash between them loses it (Phoenix and Go enqueue in the transaction) | rails | fixed, rails booking B6 |
| without `CALENDEX_SECRET_KEY`, Go boots with a random key per process; Rails and Phoenix refuse in production | go | fixed, go B1 |
| CSRF refusal answers 422 in Rails, 403 elsewhere; the contract suite does not compare it | rails | fixed, rails auth B1; contract checks it |
| `token_sha256` length and uniqueness validated in Rails only | phoenix | fixed, phoenix booking B6 |
| "2 s timeout" is total in Go and Phoenix, per phase (open, write, read) in Rails | rails | fixed, rails calendar B2: one 2 s deadline per call |
| htmx vendored and loaded, but no template uses an `hx-` attribute | go | open, owner decides (go T4) |
| stale READMEs and comments name old functions or old Rails behaviour | rails, phoenix, go | fixed in wave 23 |
