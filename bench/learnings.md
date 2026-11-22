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
