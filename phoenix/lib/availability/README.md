# availability node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/availability/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.

- Public API (the Boundary exports): `Calendex.Availability.time_zone/0`,
  `event_types/0`, `event_type/1`, `event_type_by_id/1`,
  `rules(offering, now \\ DateTime.utc_now())`, and the plain values
  `Calendex.Availability.Values.{Offering, Question, Schedule, Weekly,
  Override}` (structs with `@enforce_keys`). `event_type/1` answers nil
  for anything but a string, `event_type_by_id/1` for anything but an
  integer. `Override.kind` is the atom `:add` or `:remove` (Rails' symbol);
  times are `"HH:MM"` strings, `Override.date` a `Date`.
- Layout: the facade is the Boundary manifest and delegates to
  `Calendex.Availability.Reader`; values live under `Values`, the
  controllers, HTML modules and their shared pieces under `Web`, exported
  as `{Values, :all}` and `{Web, :all}`. Credo's ModuleDependencies counts
  every module the Boundary manifest and the specs name, so the facade
  holds nothing else (its `time_zone/0` spec says `binary()`, not
  `String.t()`, for the same count).
- Zone: `config/runtime.exs` reads `CALENDEX_TIME_ZONE` (default
  `Europe/Warsaw`) and raises on a zone `Tz` does not know, so an unknown
  zone stops the boot, as Rails' initializer does. Code reads it through
  `Application` only (`Calendex.Availability.Settings`).
- Weekdays: stored and handed out 0 Sunday .. 6 Saturday. Nothing here
  calls `Date.day_of_week/1`; slots converts (Elixir 7 = Sunday = 0).
- Columns: `time` columns are Ecto `:time_usec` in the migration (Ecto's
  `:time` would be `time(0)`; Rails' is `time`), the schema field `:time`;
  strings are `varchar` without a limit, as Rails' `t.string`. Checks,
  indexes and comments carry Rails' names and text (root V12).
- Blank form fields: Ecto 3.10+ replaces an empty value by the field's
  default, so a blank buffer would become 0. The number and `active`
  fields are cast with no empty values, so a blank one is refused (422,
  "is invalid") as Rails refuses it; `slug` and `name` keep Ecto's
  `can't be blank`.
- `questions_text` keys follow the reading: every run of characters other
  than `a-z0-9` becomes `_`, `-` included (`Follow-up` → `follow_up`).
  Rails first used `parameterize(separator: '_')`, which keeps `-` (B1);
  since Rails availability T3 it builds the key by this rule, so every
  build keys `Follow-up` alike. Transliteration is Unicode NFD with combining
  marks dropped, then I18n's default table, read at compile time from
  `fixtures/questions/transliterate.json` (`@external_resource`, generated
  from the i18n gem); any other non-ASCII letter becomes `_`, as Rails'
  `?` does. `questions_test.exs` runs every case of
  `fixtures/questions/keys.json`.
- Overlap: checked in the changeset against the database (the reading:
  "checked by the model"); the database holds only the per-row checks.
- Pages: plain controllers, no LiveView; templates are `~H` in the HTML
  modules. Forms are `<.form>` with the CSRF token; the edit form and every
  Delete button send `_method` (`patch`, `delete`) through
  `Plug.MethodOverride`. The checkbox `event_type[active]` sends `false`
  from a hidden input when unchecked (Rails sends `0`; both cast). Error
  texts are Ecto's (`has invalid format`, `is invalid`) prefixed with the
  Rails label; range errors and the flash texts copy Rails' `en.yml`.
- Status codes: a refused save is 422 (`:unprocessable_entity`); a request
  without the `event_type`, `rule` or `override` fields is 400 (no action
  clause matches, Rails' `params.expect`); an unknown id is 404
  (`Ecto.NoResultsError`), an id that is no integer 400
  (`Ecto.Query.CastError`, phoenix_ecto's default; Rails: 404). CSRF
  refusal is Plug's 403, as in auth.
- Dates on the overrides page read `December 24, 2026` (Rails'
  `l(date, format: :long)`, `Calendar.strftime/2` `"%B %d, %Y"`).
