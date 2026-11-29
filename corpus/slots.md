# Slots

The slots feature answers one question: which start times can a booker pick for this event type on these dates? It is a pure function. Inputs are the event type, the owner's schedule, busy intervals, the current time, a range of booker-local dates and the booker's zone; the output is UTC slot starts, ascending (root V3). Root V4 adds the time rules: availability is wall-clock in the owner's zone, a nonexistent local time (spring-forward) is skipped, an ambiguous one (fall-back) takes its first occurrence, and results are shown in the booker's `tz`. All three builds prove they agree by running the same JSON cases in `fixtures/slots/basic.json` and `fixtures/slots/dst.json` (slots V3 in each node spec). The node specs are `rails/packs/slots/SPEC.md`, `phoenix/lib/slots/SPEC.md` and `go/internal/slots/SPEC.md`; the binding readings are in `rails/packs/slots/README.md`.

## Side by side

| concern | rails | phoenix | go (chi) | go-fiber |
|---|---|---|---|---|
| public API | `Slots.compute(query)` in `rails/packs/slots/app/public/slots.rb` | `Calendex.Slots.compute/1` (a `defdelegate` to `Computation.starts/1`) in `phoenix/lib/slots/slots.ex` | `slots.Compute(slots.Query) ([]time.Time, error)` in `go/internal/slots/slots.go` | same as go (pure code, no web stack involved) |
| input value | `Slots::Query` (`Data.define`) in `app/public/slots/query.rb` | struct `Calendex.Slots.Query` with `@enforce_keys` in `phoenix/lib/slots/query.ex` | struct `slots.Query` with `Range` and `Interval` types in `slots.go` | same as go |
| boundary (what slots may use) | packwerk: `rails/packs/slots/package.yml` lists `packs/availability` | Boundary: `use Boundary, deps: [...], exports: [Query]` in `slots.ex` | go-arch-lint: `slots: mayDependOn: [availability]` in `go/.go-arch-lint.yml` | same as go |
| one run | class `Slots::Computation#starts` (`app/models/slots/computation.rb`) | module `Calendex.Slots.Computation.starts/1` (`computation.ex`) | unexported struct `computation` and its `starts` method (`slots.go`) | same as go |
| owner hours as minutes | class `Slots::Hours` (`hours.rb`): `candidates`, `spans`, `instant` | module `Calendex.Slots.Hours` (`hours.ex`) with a struct; same three functions | unexported `hours` struct (`hours.go`): `candidates`, `spans`, `instant` | same as go |
| wall-clock range | `Slots::Span` (`Data.define`, `span.rb`): `of`, `reaches?`, `join`, `overlaps?`, `grid` | `Calendex.Slots.Span` (`span.ex`) with the same functions | unexported `span` (`span.go`): `spanOf`, `reaches`, `join`, `overlaps`, `grid`; a bad `"HH:MM"` is `ErrClock` | same as go |
| wall-clock to UTC (root V4) | TZInfo: `zone.periods_for_local(wall)`, largest offset wins, none means skipped (`Hours#instant`) | `DateTime.from_naive/3` with `Tz.TimeZoneDatabase`: `{:ok, _}`, `{:ambiguous, first, _}`, `{:gap, _, _}` (`Hours.instant/3`) | standard library only: probe the offset 26 hours before, at and after, keep offsets that round-trip, largest wins (`hours.instant`) | same as go |
| weekday numbering | Ruby `Date#wday` (0 Sunday) | `rem(Date.day_of_week(date), 7)` in `Hours.spans/2` | `time.Weekday` (0 Sunday) | same as go |
| booker's range | `Range` of `Date`s, `cover?` on the booker-local date (`Computation#asked?`) | `Date.Range` built with step 1, `Date.compare/2` (`asked?/2`) | `slots.Range{First, Last}` as midnight-UTC times; `civil` reads the date | same as go |
| min notice and horizon | `Computation#earliest`, `Computation#dates` | `day/3`, `dates/2` | `computation.free`, the date loop in `computation.starts` | same as go |
| buffers against busy | `Computation#padded` and `Range#overlap?` | `padded/2`, `overlap?/2` with `DateTime.compare/2` | inline in `computation.free` with `slices.ContainsFunc` | same as go |
| who builds `busy` | `Booking::Openings#compute` (`rails/packs/booking/app/models/booking/openings.rb`): bookings `near` the span, padded, plus `Calendar.busy` | `Calendex.Booking.Grid.starts/3` (`phoenix/lib/booking/grid.ex`) plus `Calendex.Booking.Openings.starts/2` for Google | `(*Booking).starts`, `booked`, `busy`, `compute` in `go/internal/booking/openings.go` | same as go |
| who supplies "now" | `Booking::Openings` reads `Time.current` | the caller passes `now` into `%Openings{}` (`DateTime.utc_now()` in the controller) | `Booking.now` field, `time.Now` in production | same as go |
| Google down on slot page (root V5) | `Booking::Week.build` rescues `Calendar::Error`, recomputes with `starts_without_google`, sets `google_down` | `Calendex.Booking.Week.build/2` matches `{:error, _}` and recomputes, sets `google_down` | `(*Booking).starts` keeps the bookings, drops Google's busy and returns `down`; `weekOf` sets `googleDown` | same as go |
| shared fixtures loader | `SlotsSpec` in `rails/packs/slots/spec/support/cases.rb` | `Calendex.Slots.Cases` in `phoenix/test/support/slots_cases.ex` | `fixture` struct and `fixtures` func in `go/internal/slots/slots_test.go` | same as go |
| shared fixtures test | `rails/packs/slots/spec/public/slots_spec.rb`: one `it` per case, generated at load time | `phoenix/test/slots/slots_test.exs`: one `test` per case, generated at compile time | `TestComputeSharedCases`: one `t.Run` subtest per case, `t.Parallel()` | same as go |
| unit tests of the parts | `spec/models/slots/computation_spec.rb`, `hours_spec.rb`, `span_spec.rb` | `test/slots/computation_test.exs`, `hours_test.exs`, `span_test.exs`, `query_test.exs` | `slots_test.go`, `hours_test.go` (`TestHoursInstant`), `span_test.go` | same as go |

## Rails → phoenix

- A Ruby class with instance state (`Slots::Hours.new(schedule)`) becomes a struct plus functions that take it as the first argument. The pipe `|>` replaces method chaining. There is no hidden `self`.
- Rails asks TZInfo for every period at a local time and picks the largest offset. Elixir's `DateTime.from_naive/3` returns a tagged tuple, and each DST case becomes its own function clause. The rule from root V4 is visible in three lines (`phoenix/lib/slots/hours.ex`, `instant/3`):

  ```elixir
      wall
      |> DateTime.from_naive(zone, Tz.TimeZoneDatabase)
      |> utc()
    end

    defp utc({:ok, time}), do: DateTime.shift_zone!(time, "Etc/UTC")
    defp utc({:ambiguous, first, _second}), do: DateTime.shift_zone!(first, "Etc/UTC")
    defp utc({:gap, _before, _after}), do: nil
  ```

- Where Ruby uses `filter_map` to drop `nil` instants, Phoenix maps to `nil` and lets a function head reject it, so the "skipped" rule is a clause, not an `if` (`computation.ex`):

  ```elixir
    # nil: a wall-clock start the zone skips (.:V4).
    defp free?(_query, _earliest, nil), do: false
  ```

- `"HH:MM".split(':')` becomes a binary pattern match in the function head. A string of another shape does not match and raises `FunctionClauseError` (`phoenix/lib/slots/span.ex`, `minutes/1`):

  ```elixir
    def minutes(<<hours::binary-size(2), ":", minutes::binary-size(2)>>) do
      String.to_integer(hours) * 60 + String.to_integer(minutes)
    end
  ```

- RSpec's `each { |json| it json['name'] }` maps to ExUnit tests generated by a `for` comprehension at compile time. `@json json` stores the case in a module attribute so the test body can read it (`phoenix/test/slots/slots_test.exs`):

  ```elixir
    for file <- ~w[basic dst] do
      describe "fixtures/slots/#{file}.json" do
        for json <- Cases.cases(file) do
          @json json
          test @json["name"] do
            starts =
              @json
              |> Cases.query()
              |> Slots.compute()

            assert Cases.iso(starts) == @json["expected"]
          end
  ```

- Two traps for Rails developers, both written down in `phoenix/lib/slots/README.md`: `Date.range(first, last)` counts down when `last < first` (always pass step 1), and Elixir weeks start on Monday as 1.

## Rails → go

- Ruby raises on bad input. Go returns an error, so `Compute` has an error result: `ErrZone` for a nil zone and `ErrClock` for a time that is not `"HH:MM"`. A duration below one minute gives no grid rather than raising (`go/internal/slots/span.go`, `grid`):

  ```go
  func (s span) grid(length int) []int {
      var starts []int
      if length < 1 {
          return starts
      }

      for minute := s.from; minute+length <= s.to; minute += length {
          starts = append(starts, minute)
      }

      return starts
  }
  ```

- Go has no `periods_for_local`. `time.Date` picks an unspecified side of a repeated time and shifts a skipped one, so the build never uses it on wall-clock times. Instead it guesses an offset from three probes and keeps a guess only when the resulting instant really has that offset (`go/internal/slots/hours.go`, `hours.instant`):

  ```go
      for _, probe := range []time.Time{wall.Add(-reach), wall, wall.Add(reach)} {
          _, guess := probe.In(h.zone).Zone()
          at := wall.Add(-time.Duration(guess) * time.Second)

          if _, actual := at.In(h.zone).Zone(); actual == guess && (!found || guess > offset) {
              first, offset, found = at, guess, true
          }
      }

      return first, found
  ```

- Go has no date-only type. A `Range` holds two `time.Time`s at midnight UTC, and `civil` reads their calendar date. A Rails developer should read every Go "date" in this repo that way.
- `TZ` is a `*time.Location`, not a zone name as in Rails and Phoenix. Booking parses the name once with `time.LoadLocation` and owns the refusal of an unknown one.
- RSpec's generated examples map to table-driven subtests. Each case runs as a parallel `t.Run` (`go/internal/slots/slots_test.go`, `TestComputeSharedCases`):

  ```go
          for _, c := range cases {
              t.Run(file+"/"+c.Name, func(t *testing.T) {
                  t.Parallel()

                  starts, err := Compute(c.query(t))
                  if err != nil {
                      t.Fatal(err)
                  }

                  if got := iso(starts); !slices.Equal(got, c.Expected) {
                      t.Errorf("got %v, want %v", got, c.Expected)
                  }
              })
  ```

- The fixtures are snake_case JSON. Go reads them with struct tags (`json:"time_zone"`), and a `//nolint:tagliatelle` comment tells the linter the casing is deliberate. Ruby and Elixir read the parsed maps directly.

## Rails → go-fiber

- Nothing differs. `slots` is pure: no database, no HTTP, no clock. `go/.go-arch-lint.yml` allows it to depend on `availability` only, so neither chi nor Fiber can reach it:

  ```yaml
    slots:
      mayDependOn: [availability]
  ```

- The slot page that shows the result is the booking feature's. Both stacks call the same `(*Booking).weekOf` and render the same templ `slotPage`. `TestChiAndFiberAnswerEveryStepAlike` in `go/cmd/calendex-fiber/main_test.go` checks the bytes match.

## What differs and why

- **The DST mechanism is the real lesson.** Rails (TZInfo) and Phoenix (`Tz`) each have a library call that returns "skipped", "one" or "two" for a local time. Go's standard library has no such call, so the Go build derives it. All three pass the same nine `dst.json` cases in `Europe/Warsaw`, including the ones a naive port gets wrong: "spring-forward: fit to range end is wall-clock", "fall-back: removed override is wall-clock" and "fall-back: busy in UTC blocks only the instant it covers".
- **Where "now" comes from.** `Booking::Openings` in Rails reads `Time.current`, and specs freeze time to test it. Phoenix passes `now` through `%Openings{}`, and Go injects a `now` function into `Booking`. In all three, `Slots.compute` itself never reads a clock: `now` is an input.
- **Google down on the slot page.** Rails and Phoenix compute twice when Google fails: the first try raises or returns an error, then `starts_without_google` runs. Go fetches bookings once, notes that Google is down, and computes once with bookings only.
- **Two-day margins.** Each build looks at owner dates two days either side of the booker's range (`SPAN = 2`, `@span 2`, `dateSpan = 2`), because zone offsets differ by at most 26 hours. Booking asks for busy times over the same margin (`MARGIN`, `@margin_days`, `margin`). These constants match across builds by hand; no test compares them.
- **No §B rows.** None of the three slots nodes has a bug row. The shared fixtures were written in the Rails wave, before the other builds existed, so Phoenix and Go had a full specification to pass on day one. Compare booking, where the same behaviour (the race) had no shared fixture and every build logged bugs.
- **Bad input.** A malformed `"HH:MM"` raises `ArgumentError` in Ruby, `FunctionClauseError` in Elixir, and returns `ErrClock` in Go. Availability always stores `HH:MM`, so this never happens in practice; the difference shows how each language handles a should-not-happen case.

## Exercises

1. **A zone with a 30-minute DST shift.** Add a case to `fixtures/slots/dst.json` for `Australia/Lord_Howe`, whose clocks move by 30 minutes, and write its `expected` by hand. Run it in Go first: `TestComputeSharedCases` in `go/internal/slots/slots_test.go`. Then run `phoenix/test/slots/slots_test.exs` and see whether `Tz` agrees. Keep the case on a branch: changing shared fixtures changes the product for all builds.
2. **Go: a fuzz test.** Add `FuzzCompute` to `go/internal/slots/slots_test.go` (tests stay in the mirror file). Feed it random weekly ranges and durations and assert that results are ascending, in UTC, and that none starts before `Now`. Run `go test -fuzz=FuzzCompute ./internal/slots` from `go/`.
3. **Phoenix: refuse a bad clock without raising.** Make `Calendex.Slots.Span.minutes/1` return an error tuple for anything that is not `"HH:MM"`, and carry it out of `Calendex.Slots.compute/1` as Go does with `ErrClock`. Touch `phoenix/lib/slots/span.ex`, `hours.ex`, `computation.ex`, and the caller `phoenix/lib/booking/grid.ex`. Prove it with a new case in `phoenix/test/slots/span_test.exs` and keep `slots_test.exs` green.
4. **Go: Google down without a second pass, in Phoenix.** Port Go's single-pass approach to `Calendex.Booking.Openings.starts/2` and `Calendex.Booking.Week.build/2`, so a Google error returns starts computed from bookings only, plus a flag. Prove it with `phoenix/test/booking/week_test.exs` and `openings_test.exs`.
