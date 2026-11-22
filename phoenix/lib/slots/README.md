# slots node: Phoenix choices

The node spec (`SPEC.md`) is the law and `rails/packs/slots/README.md`
holds the readings every build copies (root C16). This file records only
what the Phoenix build had to choose where Rails did not already fix it.
Every case of `fixtures/slots/*.json` runs unchanged in
`test/slots/slots_test.exs` (loaded by `test/support/slots_cases.ex`).

- Public API (the Boundary exports): `Calendex.Slots.compute/1` and the
  struct `Calendex.Slots.Query` (`@enforce_keys`: `offering`, `schedule`,
  `busy`, `now`, `range`, `tz`, Rails' `Slots::Query` members). The answer
  is a list of `DateTime`s in `Etc/UTC`, ascending; `DateTime.to_iso8601/1`
  gives the cases' `...Z` strings.
- Inputs: `offering` and `schedule` are availability's values
  (`Calendex.Availability.Values.Offering`, `Schedule`); `busy` is a list
  of `{start, end}` `DateTime` pairs, end exclusive, the shape
  `Calendex.Calendar.busy/2` answers (Ruby's `start...end` Range); any zone
  is accepted, since only `DateTime.compare/2` reads them. `now` is a
  `DateTime`. `range` is a `Date.Range` with step 1 (build it with
  `Date.range(first, last, 1)`: Elixir's two-argument form counts down when
  `last < first`); only its `first` and `last` are read.
- Weekdays: `Date.day_of_week/1` counts 1 Monday .. 7 Sunday; slots reads
  `rem(day, 7)` so it matches the 0 Sunday .. 6 Saturday of
  `Values.Weekly`.
- DST (root V4): `DateTime.from_naive/3` with `Tz.TimeZoneDatabase` on the
  wall-clock start; `{:gap, _, _}` is skipped, `{:ambiguous, first, _}`
  takes `first` (the earlier instant, the larger offset), as Rails'
  `periods_for_local(...).max` offset does.
- Layout: the facade `Calendex.Slots` is the Boundary manifest and
  delegates to `Calendex.Slots.Computation`; `Span` (wall-clock minute
  ranges) and `Hours` (a schedule as minutes, and the one UTC mapping)
  mirror Rails' `Slots::Span` and `Slots::Hours`. Nothing reads the clock,
  the database or the network.
