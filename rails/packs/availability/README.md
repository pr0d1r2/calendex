# availability pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them so the three builds hold
the same rows and serve the same admin pages.

## Tables

- Every table has the spec columns plus `id`, `created_at`, `updated_at`
  (root V12). All spec columns are `NOT NULL`.
- `event_types`: defaults `buffer_before_min` 0, `buffer_after_min` 0,
  `min_notice_min` 0, `horizon_days` 60, `questions` `[]`, `active` true.
  Unique index on `slug`; checks `slug ~ '^[a-z0-9-]+$'`,
  `duration_min BETWEEN 5 AND 480`, the three minute columns `>= 0`,
  `horizon_days >= 1`.
- `questions` is a JSON array of `{"key": .., "label": .., "required": ..}`:
  key `[a-z0-9_]+` and unique within the event type (it is the `<q>` of root
  §I `answers[<q>]`), label non-blank text, required a boolean. No other
  fields.
- `availability_rules.weekday`: 0 Sunday .. 6 Saturday (Ruby `wday`,
  PostgreSQL `EXTRACT(DOW)`, Go `time.Weekday`; Elixir counts 1 Monday ..
  7 Sunday and must convert).
- `start_time`, `end_time` are PostgreSQL `time` (no zone), wall-clock in
  `CALENDEX_TIME_ZONE` exactly as the owner typed them. There is no zone
  column: the zone is the one env value. The range is `[start, end)` within
  one local day; check `start_time < end_time` (so no range reaches 24:00;
  the latest end is 23:59). Never convert these to UTC on the way in or out.
- `date_overrides.kind` is the text `add` or `remove` (check constraint).
  `date` is a local date in `CALENDEX_TIME_ZONE`.
- Two weekly ranges on one weekday may not overlap, nor two overrides of one
  kind on one date; touching ends (`09:00-12:00`, `12:00-13:00`) are fine.
  An `add` and a `remove` may overlap: remove wins (root V3). Checked by the
  model, not the database.

## Slugs

A slug may not be a first path segment the app already serves:
`admin`, `assets`, `b`, `login`, `logout`, `oauth`, `rails`, `up`.

## Public API (what slots and booking read)

- `time_zone` is `CALENDEX_TIME_ZONE`, default `Europe/Warsaw` (the contract
  suite's). An unknown zone stops the boot.
- Event types are handed out as plain values (`Offering`: id, slug, name,
  duration_min, buffer_before_min, buffer_after_min, min_notice_min,
  horizon_days, questions as `Question` key/label/required), never records.
  `event_types` lists the active ones by name; `event_type(slug)` finds an
  active one; `event_type_by_id(id)` finds any, inactive too, for a booking
  that outlives its event type being switched off.
- `rules(event_type)` returns a `Schedule`: the zone, every weekly range
  (`Weekly`: weekday, start_time, end_time) by weekday then start, and the
  overrides (`Override`: date, start_time, end_time, kind `add` | `remove`)
  from today to today + `horizon_days`, today taken in the owner's zone.
  Times are `"HH:MM"` strings; turning them into UTC instants, DST included
  (root V4), is slots' job.

## Admin pages

All under the owner guard (`/login` with 303 without the session), every
form with the CSRF token. Each page carries the admin nav (`#admin-nav`), the
logout form (`#logout-form`), an `h1`, and a flash notice as `#notice`.
Success answers 303 back to the list; a refused save renders the page or form
again with 422 and the reasons in `#errors`.

- `/admin/event_types`: list `#event-types`, rows `#event-type-<id>`, link
  `#new-event-type` to `/admin/event_types/new`; edit at
  `/admin/event_types/:id/edit`. One form `#event-type-form` with fields
  `event_type[name]`, `[slug]`, `[duration_min]`, `[buffer_before_min]`,
  `[buffer_after_min]`, `[min_notice_min]`, `[horizon_days]`,
  `[questions_text]`, `[active]`. POST `/admin/event_types` creates,
  PATCH `/admin/event_types/:id` updates, DELETE `/admin/event_types/:id`
  deletes (form `#delete-event-type-<id>`). PATCH and DELETE travel as POST
  with `_method` (Rails, Phoenix `Plug.MethodOverride`; Go needs the same
  override).
- `questions_text` is the questions as text: one label per line, a trailing
  `*` marks it required; the key is the label lowercased, transliterated to
  ASCII, every run of other characters turned into `_` and trimmed of `_`
  (`What to discuss? *` → key `what_to_discuss`, required; `Follow-up` →
  `follow_up`). Transliteration is Unicode NFD with combining marks
  dropped (`Ünïcödé` → `unicode`), then Rails' I18n default table for the
  letters NFD leaves whole (`ß`→`ss`, `æ`→`ae`, `œ`→`oe`, `ø`→`o`,
  `ł`→`l`, `đ ð`→`d`, `þ`→`th`, `ı`→`i`, `ħ`→`h`, `ŧ`→`t`, `ĳ`→`ij`,
  `ĸ`→`k`, `ŀ`→`l`, `ŋ`→`ng`, `ŉ`→`'n`, `×`→`x`); any other non-ASCII
  character is a gap like any other character (`中文 name` → `name`).
  The shared cases are `fixtures/questions/keys.json`; the table itself,
  as the i18n gem holds it, is `fixtures/questions/transliterate.json`,
  which Phoenix and Go embed and a Rails spec holds equal to I18n's (to
  regenerate: dump
  `I18n::Backend::Transliterator::HashTransliterator::DEFAULT_APPROXIMATIONS`
  as JSON, one entry per line, by code point). Blank lines are
  skipped; a label that leaves no key, or two labels with one key, is
  refused.
- `/admin/availability`: weekly ranges `#rules`, rows `#rule-<id>`
  (`Monday 09:00-17:00`), form `#rule-form` with `rule[weekday]` (a select,
  Monday first, values 0..6), `rule[start_time]`, `rule[end_time]`
  (`HH:MM`); POST `/admin/availability` adds, DELETE
  `/admin/availability/:id` removes (`#delete-rule-<id>`).
- `/admin/overrides`: `#overrides`, rows `#override-<id>`, form
  `#override-form` with `override[date]` (`YYYY-MM-DD`),
  `override[start_time]`, `override[end_time]`, `override[kind]`
  (`add` | `remove`); POST `/admin/overrides` adds, DELETE
  `/admin/overrides/:id` removes (`#delete-override-<id>`).
- Both range pages say which zone the hours are in, `#time-zone`.
- Ranges have no edit form: delete and add again.
