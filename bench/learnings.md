# Cross-language learnings

One row per learning a wave worker reported (root V17, T15): a technique
one build has that another should copy, or a gap. `port to` names the
builds that should take it; `status` is `open`, `ported` or `rejected`
with a reason. Rows feed `bench/parity.md` when they touch the gate.

| date | from | node | learning | port to | status |
|---|---|---|---|---|---|
| 2026-11-22 | rails | mail | an inspectable outbox comes free (`ActionMailer::Base.deliveries`); Go needed a 150-line fake SMTP server | go | open |
| 2026-11-22 | go | mail | tests read the wire bytes back with standard MIME parsers; Rails specs inspect mail objects before encoding | rails, phoenix | open |
| 2026-11-22 | go | mail | fake SMTP refuses any single step (greeting, AUTH, MAIL, RCPT, DATA, end) ∴ every delivery failure path tested; Rails never exercises SMTP failures | rails, phoenix | open |
| 2026-11-22 | go | mail | mirror rule leaves no home for shared test helpers (no `testhelpers_test.go`) | go (gate rule) | open |
| 2026-11-22 | phoenix | mail | real SMTP round trip read back through the Mailpit API catches missing libs and mangled MIME; Rails tests only the `:test` delivery method | rails | open |
| 2026-11-22 | phoenix | mail | `now` passed as an argument (`Ics.build/4`) replaces time travel in tests | rails | open |
| 2026-11-22 | rails | mail | ActionMailer sends ASCII attachments 7bit; Swoosh and Go force base64 (same decoded bytes) | - | rejected: no behaviour difference |
| 2026-11-22 | phoenix | mail | Credo caps a module at 10 dependencies ∴ facade + internals shape; Rails has no such cop | rails | open |
| 2026-11-22 | phoenix | auth | CSRF per test conn (`plug_skip_csrf_protection`) is async-safe; Rails flips a global `allow_forgery_protection` | rails | open |
| 2026-11-22 | phoenix | auth | one guard covers HTTP and socket (`on_mount` + `redirect(status: 303)`) | - | open |
| 2026-11-22 | rails | auth | guard inherited from `Auth::AdminController`; Phoenix modules must each remember `plug`/`on_mount` ∴ candidate custom Credo check "every /admin module uses RequireOwner" | phoenix | open |
| 2026-11-22 | phoenix | auth | router → node controller refs are runtime dispatch: Boundary and packwerk both blind to routes; candidate: route-table check against hub graph | rails, phoenix, go | open |
| 2026-11-22 | phoenix | auth | one-queue-per-Oban-worker Credo check still TODO (first worker landed) | phoenix | open |
| 2026-11-22 | go | auth | single-use redeem as one conditional UPDATE checked by rows affected; Rails locks, selects, updates | rails | open |
| 2026-11-22 | rails | auth | session, flash, CSRF ship with the stack; Go wrote ~150 lines and a late session write after the response is lost | go | open |
| 2026-11-22 | go | auth | `CrossOriginProtection` (Fetch metadata) refuses cross-site POST even with a valid token; Rails & Phoenix lack a default | rails, phoenix | open |
| 2026-11-22 | go | auth | guard on the whole `/admin` prefix ∴ no node can forget it (unknown /admin path w/o session → 303, not 404) | phoenix | open |
| 2026-11-22 | go | auth | go-job-queue gate row still TODO (first River job landed; covered by a test only) | go | open |
