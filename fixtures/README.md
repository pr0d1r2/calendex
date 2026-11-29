# fake-google

A forged Google Calendar and OAuth server for the three calendex builds
(`fixtures/SPEC.md`). Known differences from real Google, which builds
must not rely on either way:

- The `Date` response header varies; the same-bytes rule (V1) covers
  status and body only.
- PATCH is stateless: fields a patch omits come from `event.json`, not
  from the event that was inserted.
- The `refresh_token` grant returns `refresh_token` too; real Google
  usually leaves it out.
- `sequence` is 0 on insert and 1 on any PATCH that moves `start` or
  `end` (else 0), whatever the event's history: the fake keeps no state.
- PATCH and DELETE of an id the fake never issued succeed (200 with that
  id, 204); real Google answers 404, or 410 once deleted.
- `/token` checks only `grant_type` and the code or refresh token; it
  ignores `client_id`, `client_secret` and `redirect_uri`.
- freeBusy fails only on a bad token (401) or a bad body (400): it has no
  500 or timeout driver, so a build's free/busy error and timeout paths
  (root V5) are tested against its own stubs, and in the bench only
  `FAKE_GOOGLE_LATENCY_MS` slows it. An event insert fails with 500 for
  a summary holding `[fail]` (fixtures C3).
- `freebusy.json` is parsed once per process (B3), so an edit to it needs
  a rebuild and restart, as any embedded fixture does.

Fixtures for the builds' own tests live beside this crate and are read
by every build's suite, not by the fake: `slots/*.json` (shared slot
cases, root V3, V4) and `questions/*.json` (question keys and the letter
table, availability T3).
