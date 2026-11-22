# availability node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/availability/README.md`
the binding readings (root C16). These are the choices the Go stack made
where neither said, and the places it reads Rails differently.

- API: `availability.New(availability.ConfigFromEnv(os.Getenv), pool)`
  returns an error for an unknown `CALENDEX_TIME_ZONE` (default
  `Europe/Warsaw`), so `cmd/calendex` stops the boot; `"Local"` is refused
  too, as it names no zone. `Routes()` mounts the three admin prefixes.
- For slots and booking: `TimeZone()`, `EventTypes(ctx)`,
  `EventType(ctx, slug)` and `EventTypeByID(ctx, id)` (each `(Offering,
  found bool, error)`), `Rules(ctx, offering)` → `Schedule`. Values, never
  rows: `Offering` (ints as `int`, `Questions []Question`), `Weekly`
  (`Weekday time.Weekday`), `Override` (`Kind` is `availability.Add` |
  `availability.Remove`). Go has no calendar-date type, so
  `Override.Date` is a `time.Time` at midnight UTC: read its `Date()`,
  never its instant. `Schedule.TimeZone` is the `*time.Location` itself.
- Wall clock (availability:V2): range times go in and come out of
  PostgreSQL as text (`'HH:MM:SS'::time`, `to_char(.., 'HH24:MI')`), so no
  Go zone or `time.Time` instant ever touches them. A time field may send
  `HH:MM` or `HH:MM:SS`; seconds are stored as sent and pages show `HH:MM`.
- `_method`: net/http and chi have no method override, so each of the
  three prefixes (`/admin/event_types`, `/admin/availability`,
  `/admin/overrides`) runs a `methodOverride` middleware before routing:
  a POST whose `_method` is PATCH, PUT or DELETE (any case) becomes that
  method, as `Rack::MethodOverride`. It is scoped to this node's prefixes,
  not the whole router; chi routes a mounted router by the method its
  parent matched, so the middleware sets `RouteMethod` too.
- Slug uniqueness is the index's, read without an error: `INSERT .. ON
  CONFLICT (slug) DO NOTHING RETURNING id` and an `UPDATE .. WHERE NOT
  EXISTS` another row with the slug; no row means taken. One query where
  Rails selects then inserts, and a refusal never aborts a transaction.
  A unique-index error from a race reads the same. "has already been
  taken" therefore shows only once every other field is valid.
- Overlap (two ranges of one weekday, or of one kind on one date) is the
  insert's own `WHERE NOT EXISTS`: one query where Rails selects then
  inserts; concurrent adds can still both win, as in Rails.
- Refusals use the Rails en locale's words and attribute names, in the
  model's validation order, one message per field: a blank number says
  "can't be blank" only, where Rails adds "is not a number". A number
  above int32 says "must be less than or equal to 2147483647" where Rails
  fails the save with a 500. A time or date that is not one (`25:00`,
  `2026-02-30`) is "can't be blank", as Rails casts it to nil.
- Booleans read as Rails' type does (`0`, `f`, `false`, `off` and their
  capitals false; blank refused). Duplicate fields take the last value, as
  Rack does, so the form's hidden `active=0` before the checkbox works.
- A form without any `scope[field]` (`event_type`, `rule`, `override`)
  is 400, as `params.expect`. An id that is not a positive integer, or no
  row's, is 404.
- Question keys follow the reading, not Rails' `parameterize`: every run
  of characters outside `[a-z0-9]` is one `_`, a hyphen too (`Follow-up` →
  `follow_up`). Rails' `parameterize(separator: '_')` keeps `-`, then
  refuses the key against `[a-z0-9_]+`. Transliteration is lowercase, NFD
  with marks dropped, then I18n's default table, embedded from
  `transliterate.json`: a copy of `fixtures/questions/transliterate.json`
  (generated from the i18n gem) that `go generate ./internal/availability`
  refreshes, since `go:embed` cannot reach outside the module; the gate's
  `transliterate-copy` row and a test refuse a stale copy. A letter with no
  ASCII form leaves a gap, as Rails' `?` does. `questions_test.go` runs
  every case of `fixtures/questions/keys.json`.
- Dates on `/admin/overrides` use Rails' en `:long` format,
  `December 04, 2026` (zero-padded day).
- CSRF refusal is auth's 403; an unknown `/admin/...` path without the
  session is auth's 303.
- Page text is the Rails locale's, as constants: Go has no i18n here.
