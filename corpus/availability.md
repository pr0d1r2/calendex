# Availability

The availability feature holds what the owner offers and when: event types (slug, duration, buffers, minimum notice, horizon, questions), weekly rules and date overrides, each edited on an owner-only admin page (root §I `/admin/event_types`, `/admin/availability`, `/admin/overrides`). Rule and override times are stored as wall-clock times in `CALENDEX_TIME_ZONE` and are never converted to UTC (root V4). The feature also hands the slot computation one value, the schedule, that root V3 reads ("inside weekly availability ∪ added overrides, ∉ removed overrides"). The node specs are `rails/packs/availability/SPEC.md`, `phoenix/lib/availability/SPEC.md` and `go/internal/availability/SPEC.md`. Rails' `rails/packs/availability/README.md` holds the readings the other builds copy (root C16).

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| tables | migrations `rails/db/migrate/20261125200000_create_event_types.rb`, `..._create_availability_rules.rb`, `..._create_date_overrides.rb` | Ecto migrations `phoenix/priv/repo/migrations/20261125211000_create_event_types.exs`, `..._create_availability_rules.exs`, `..._create_date_overrides.exs` | goose SQL `go/db/migrations/00003_create_event_types.sql`, `00004_create_availability_rules.sql`, `00005_create_date_overrides.sql` | same as go |
| event type model | ActiveRecord `Availability::EventType` in `rails/packs/availability/app/models/availability/event_type.rb` | Ecto schema `Calendex.Availability.EventType` and its `changeset/2` in `phoenix/lib/availability/event_type.ex` | no model: `eventTypeForm` (strings) and its `validate` method in `go/internal/availability/event_types.go`; rows are sqlc's `queries.EventType` | same as go |
| event type validation | `validates` macros plus `questions_well_formed`; slug uniqueness by `uniqueness: true` (a SELECT) | changeset pipeline: `validate_required`, `validate_format`, `validate_exclusion`, `unsafe_validate_unique`, `unique_constraint` | hand-written checks into a `refusals` slice (`go/internal/availability/fields.go`); slug uniqueness is the index, read through `INSERT .. ON CONFLICT (slug) DO NOTHING` in `queries/event_types.sql` (`CreateEventType`) | same as go |
| wall-clock range rules | concern `Availability::TimeRange` (`time_range.rb`), included by `AvailabilityRule` and `DateOverride` | helper module `Calendex.Availability.TimeRange.validate/2`, called from `AvailabilityRule.changeset/1` and `DateOverride.changeset/1` | `refusals.timeRange` in `fields.go`, called by `ruleForm.validate` and `overrideForm.validate` in `ranges.go` | same as go |
| overlap of sibling ranges | validation `overlaps_no_sibling`: an `exists?` query before the insert | `validate_no_overlap` in `TimeRange`: `Repo.exists?` in the changeset | the insert itself: `INSERT .. SELECT .. WHERE NOT EXISTS` in `queries/ranges.sql` (`CreateRule`, `CreateOverride`); no row back means overlap (`added` in `ranges.go`) | same as go |
| handing hours to slots | `Availability.rules(event_type)` in `app/public/availability.rb` → `Availability::Schedule` value | `Calendex.Availability.rules/2` → `Reader.rules/2` → `Hours.schedule/3` (`phoenix/lib/availability/hours.ex`) → `Values.Schedule` | `(*Availability).Rules` in `availability.go` → `availability.Schedule` struct | same as go |
| plain values for other nodes | `Data.define` values in `app/public/availability/` (`Offering`, `Schedule`, `Weekly`, `Override`, `Question`) | structs with `@enforce_keys` in `phoenix/lib/availability/values/` | structs `Offering`, `Weekly`, `Override`, `Schedule` and type `Kind` in `availability.go` | same as go |
| routes | `resources` in `rails/packs/availability/config/routes/availability.rb` | `resources` in `CalendexWeb.Router` (`phoenix/lib/calendex_web/router.ex`) | `(*Availability).Routes` returns three `web.Table`s (`routes.go`), mounted on chi by `web.NewRouter` | same tables mounted by `fiberweb.New` through `mount` in `go/internal/web/fiberweb/mount.go` |
| PATCH and DELETE from HTML forms | `Rack::MethodOverride` (Rails default) | `Plug.MethodOverride` | `web.OverrideMethod` read by the chi middleware `methodOverride` in `go/internal/web/nethttp.go`, which must also set chi's `RouteMethod` | `override` in `fiberweb/mount.go`: calls `c.Method(method)` and lets Fiber route again |
| controllers | `Availability::EventTypesController`; `Availability::RangesController` base with `RulesController` and `OverridesController` subclasses | `Web.EventTypeController`; shared `Web.Ranges` functions called by `Web.RuleController` and `Web.OverrideController` | handler methods `createEventType`, `updateEventType`, `createRule`, `createOverride`, `remove` in `event_types.go` and `ranges.go` | same as go |
| admin guard (root V11) | base class `Auth::AdminController` | `plug Calendex.Auth.RequireOwner` in each controller | auth's `Gate` guards every `/admin` path before routing | same `Gate`, run by `gate` in `fiberweb/mount.go` |
| forms and pages | ERB in `app/views/availability/` (`event_types/_form.html.erb`, `rules/index.html.erb`, `overrides/index.html.erb`) | `~H` templates in `Web.EventTypeHTML`, `Web.RuleHTML`, `Web.OverrideHTML`, `Web.Components` | templ: `EventTypesPage`, `NewEventTypePage`, `EditEventTypePage` in `event_type_pages.templ`; `RulesPage`, `OverridesPage` in `range_pages.templ` | same as go |
| refused save | `render(..., status: :unprocessable_content)` | `put_status(:unprocessable_entity)` then render the changeset | the page again with `http.StatusUnprocessableEntity` and the `refusals` | same as go |
| question keys | `Availability::Questions.key` (`questions.rb`), cases in `fixtures/questions/keys.json` | `Calendex.Availability.Questions` (`questions.ex`), same cases | `questionKey` in `questions.go`, same cases; letter table embedded from `go/internal/availability/transliterate.json` | same as go |

## Rails → phoenix

- An ActiveRecord model mixes data, queries and validation in one class. Ecto splits them: the `schema` block is only the shape, `changeset/2` is a pure function that casts and checks params, and `Repo.insert/1` does the write. Validations read as one pipeline (`phoenix/lib/availability/event_type.ex`, `changeset/2`):

  ```elixir
    |> cast(params, @settings, empty_values: [])
    |> cast(params, @texts, empty_values: empty_values())
    |> put_questions()
    |> validate_required(@required)
    |> validate_format(:slug, @slug)
    |> validate_exclusion(:slug, @reserved, message: "is reserved")
    |> validate_number(:duration_min, greater_than_or_equal_to: 5, less_than_or_equal_to: 480)
    |> validate_minutes()
    |> validate_number(:horizon_days, greater_than_or_equal_to: 1)
    |> validate_questions()
    |> unsafe_validate_unique(:slug, Repo)
    |> unique_constraint(:slug, name: :index_event_types_on_slug)
  ```

- `validates :slug, uniqueness: true` maps to two calls. `unsafe_validate_unique` runs a SELECT early so the form can show the error. `unique_constraint` turns the index error into a changeset error when two saves race. The word "unsafe" is Ecto saying out loud what Rails leaves implicit: the SELECT alone cannot prevent a duplicate.
- A Rails concern (`Availability::TimeRange`, with `included do ... validate ...`) becomes a plain module whose function takes and returns a changeset. The caller passes in how to find siblings as a function (`phoenix/lib/availability/time_range.ex`):

  ```elixir
  def validate(changeset, siblings) do
    changeset
    |> validate_required([:start_time, :end_time])
    |> validate_start_before_end()
    |> validate_no_overlap(siblings)
  end
  ```

- `if record.save ... else render` becomes pattern matching on `{:ok, _}` or `{:error, changeset}`. The shared range actions are plain functions that take a `page` map, not a base class (`phoenix/lib/availability/web/ranges.ex`, `create/3`):

  ```elixir
  def create(conn, page, params) do
    params
    |> page.schema.changeset()
    |> Repo.insert()
    |> saved(conn, page)
  end
  ```

- Ecto 3.10+ turns an empty form value into the field's default, so a blank buffer would silently become 0. Rails refuses it. Phoenix casts the number fields with `empty_values: []` (see the first excerpt) to match Rails. This is a quiet difference worth knowing when porting forms.
- Elixir counts weekdays 1 (Monday) to 7 (Sunday). The stored value stays 0 (Sunday) to 6 (Saturday) as in Rails, PostgreSQL and Go, and only slots converts (`rem(Date.day_of_week(date), 7)` in `Calendex.Slots.Hours.spans/2`).

## Rails → go

- Go has no model layer. A form is a struct of raw strings, `validate` returns both the typed sqlc parameters and the list of refusals, and the handler decides what to do. That is an ActiveModel form object written out by hand (`go/internal/availability/event_types.go`, `eventTypeForm.validate`):

  ```go
    errs.present("Slug", f.Slug)

    if !slugFormat.MatchString(f.Slug) {
        errs.add("Slug", "is invalid")
    }

    if slices.Contains(reservedSlugs, f.Slug) {
        errs.add("Slug", "is reserved")
    }

    errs.present("Name", f.Name)
  ```

- An ActiveRecord scope plus a validation becomes one named SQL query. sqlc generates the Go function (`CreateRule`) from it. The overlap check lives inside the INSERT, so there is no separate `exists?` round trip (`go/internal/availability/queries/ranges.sql`, `CreateRule`):

  ```sql
  INSERT INTO availability_rules (weekday, start_time, end_time, created_at, updated_at)
  SELECT
  sqlc.arg(weekday)::integer, sqlc.arg(start_time)::text::time, sqlc.arg(end_time)::text::time,
  now() AT TIME ZONE 'UTC', now() AT TIME ZONE 'UTC'
  WHERE NOT EXISTS (
  SELECT 1 FROM availability_rules AS sibling
  WHERE sibling.weekday = sqlc.arg(weekday)::integer
  AND sibling.start_time < sqlc.arg(end_time)::text::time
  AND sibling.end_time > sqlc.arg(start_time)::text::time
  )
  RETURNING id;
  ```

- Rails' `skip_time_zone_conversion_for_attributes` keeps `time` columns wall-clock. Go goes further: times go in and out of PostgreSQL as `'HH:MM'` text (`to_char(start_time, 'HH24:MI')` in `ListRules`), so no Go `time.Time` or zone ever touches them (availability V2).
- `config/routes.rb` `resources` becomes a data table of routes per URL prefix. `Override: true` asks the web stack to read `_method` first (`go/internal/availability/routes.go`, `Routes`):

  ```go
        {Prefix: rulesPath, Override: true, Routes: []web.Route{
            {Method: http.MethodGet, Path: "/", Handle: a.listRules},
            {Method: http.MethodPost, Path: "/", Handle: a.createRule},
            {Method: http.MethodDelete, Path: idPath, Handle: a.deleteRule},
        }},
  ```

- `Time.current` becomes an injected clock (`a.now()`), and the owner's "today" is computed explicitly in `(*Availability).Rules`. Go has no date-only type, so a date is a `time.Time` at midnight UTC whose `Date()` is read, never its instant.
- Rails' `params.expect(rule: [...])` becomes `scoped(req, "rule")` in `fields.go`, which reads `rule[field]` keys by hand and returns false (answered with 400) when there are none.

## Rails → go-fiber

- All availability code is shared with the chi build. Go availability V3 (`go/internal/availability/SPEC.md`) requires `_method` to work only under the three admin prefixes and before routing on every web stack. The only availability-specific difference is how `_method` reaches the router. chi needs a middleware that rewrites both `r.Method` and chi's own `RouteMethod`. Fiber lets a `Use` handler change the method and route again (`go/internal/web/fiberweb/mount.go`, `override`):

  ```go
  func override(c fiber.Ctx) error {
    var req web.Request = newRequest(c)
    if method, ok := web.OverrideMethod(req); ok {
        c.Method(method)
    }

    return c.Next() //nolint:wrapcheck // the route's own error, for Fiber's error handler.
  }
  ```

- A handler never sees `*http.Request` or `fiber.Ctx`. It gets the neutral `web.Request` and returns a `web.Reply`, so the same `createRule` serves both stacks. That is the closest Go gets to Rack: one interface under every framework (`go/internal/web/README.md`).
- Fiber copies strings it hands to handlers (`strings.Clone` in `fiberweb/request.go`) because fasthttp reuses its buffers. Rails developers never think about this. It matters as soon as a value outlives the request.

## What differs and why

- **Where the overlap check runs.** Rails and Phoenix SELECT and then INSERT (`overlaps_no_sibling`, `validate_no_overlap`). Go puts the check inside the INSERT. The Go README says plainly that this saves a round trip but does not close the race: under READ COMMITTED, two concurrent adds can both pass the `NOT EXISTS`, as they can in Rails. None of the builds puts an exclusion constraint on `availability_rules` (the table is owner-only, one writer), unlike `bookings` (root V2).
- **Slug uniqueness.** Rails validates with a SELECT. Phoenix does a SELECT and also maps the index error. Go relies on the index alone (`ON CONFLICT (slug) DO NOTHING`), so "has already been taken" only shows once every other field is valid. `TestSavedReadsARacedUniqueIndexAsTaken` in `event_types_test.go` covers the race path.
- **Messages.** Phoenix and Go copy Rails' English messages and their order, which root V1 (byte-equal pages) needs. Go collapses some: a blank number says only "can't be blank" where Rails adds "is not a number", and a number above int32 is refused where Rails answers 500 (`go/internal/availability/README.md`).
- **Ids that are not integers.** Rails answers 404. Phoenix answers 400 (`Ecto.Query.CastError`, phoenix_ecto's default). Go answers 404 (`pathID` in `routes.go`). This is recorded in `phoenix/lib/availability/README.md`, not as a §B row.
- **Question keys (availability B1 in both Rails and Phoenix).** Rails first used `parameterize`, which keeps `-`, so a label like "Follow-up" made an invalid key. Phoenix followed the README's written rule instead and keyed it `follow_up`; its B1 row records the mismatch with Rails, so a port that obeyed the spec found a bug in the reference build. The fix (availability T3) wrote the key rule out in the README, and `Availability::Questions.key` now builds the key by hand (NFD, I18n transliteration, runs of other characters to `_`). All three builds run the shared cases in `fixtures/questions/keys.json`. `phoenix/lib/availability/README.md` said Rails keeps `-` and refuses "Follow-up" until wave 23 corrected it, and Phoenix's B1 row now names Rails T3 as the fix. Go embeds a copy of the transliteration table because `go:embed` cannot reach outside the module, and a gate row (`transliterate-copy` in `.pklith`) keeps the copy byte-equal. Lesson: when behaviour depends on a library's quirks, pin it with shared fixtures, not prose.
- **Boot-time zone check.** All three refuse an unknown `CALENDEX_TIME_ZONE` at boot. Go also refuses `"Local"` because `time.LoadLocation("Local")` succeeds but names no real zone (`go/internal/availability/config.go`, `errLocalZone`).

## Exercises

1. **Phoenix: 404 for a non-integer id.** Make `DELETE /admin/availability/abc` answer 404 as Rails and Go do. Touch `phoenix/lib/availability/web/ranges.ex` (`delete/3`) and `phoenix/lib/availability/web/event_type_controller.ex` (`find/1`). Prove it with a new case in `phoenix/test/availability/web/rule_controller_test.exs` and `event_type_controller_test.exs`.
2. **Go: the Rails double message for a blank number.** Make a blank duration report both "can't be blank" and "is not a number". Touch `refusals.integer` in `go/internal/availability/fields.go`. Prove it by updating `TestValidateRefusesEachFieldInTheRailsOrder` in `go/internal/availability/event_types_test.go` and the matching case in `fields_test.go`.
3. **Phoenix: an overlap check that holds under concurrency.** Wrap the range insert in `Repo.transact/1` and take `pg_advisory_xact_lock` on the weekday (or the date and kind) before `validate_no_overlap` runs, the same pattern booking uses for days. Touch `phoenix/lib/availability/web/ranges.ex` and `time_range.ex`. Prove it with a test in `phoenix/test/availability/availability_rule_test.exs` that inserts two overlapping rules from two `Task`s under `Sandbox.unboxed_run` and expects one `{:ok, _}` and one `{:error, _}`. The pattern to copy is `Calendex.Booking.BookerRaceTest` in `phoenix/test/booking/booker_test.exs`.
4. **go-fiber: one more parity step.** Add a step to the chi-versus-Fiber script that sends a `_method=delete` POST to `/admin/overrides/{id}` for an id that does not exist, and expect the same 404 on both. Touch `go/cmd/calendex-fiber/main_test.go` (`TestChiAndFiberAnswerEveryStepAlike`). Check the script first: if it already has that step, pick an uppercase path such as `/Admin/overrides`, where Fiber's `CaseSensitive` setting matters.
