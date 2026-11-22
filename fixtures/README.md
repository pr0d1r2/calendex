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
