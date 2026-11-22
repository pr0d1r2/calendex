# slots node (Go): choices Rails did not fix

The node spec (`SPEC.md`) is the law and `rails/packs/slots/README.md` the
binding readings (root C16); every rule there holds here unchanged, and
`slots_test.go` runs every case of `fixtures/slots/*.json` as it is. These
are the choices the Go stack made where neither said.

- API: `slots.Compute(slots.Query{...}) ([]time.Time, error)`, the free
  slot starts, UTC (`Location() == time.UTC`), ascending; an empty slice,
  never nil, when none is free. `Query` holds `Offering`
  (`availability.Offering`), `Schedule` (`availability.Schedule`), `Busy
  []slots.Interval{Start, End}` (end exclusive), `Now`, `Range
  slots.Range{First, Last}` and `TZ`.
- Dates: Go has no calendar-date type, so `Range.First` and `Range.Last`
  are read as written (`Date()`), as `availability.Override.Date`: midnight
  UTC by convention, never an instant.
- `TZ` is the booker's `*time.Location`, not a zone name as in Rails:
  booking parses the name once (`time.LoadLocation`) and owns the refusal
  of an unknown one, so `Compute` takes the same kind of value as
  `Schedule.TimeZone`. A nil zone on either is `slots.ErrZone`.
- Errors where Ruby raises: a weekly or override time that is not
  `HH:MM` is `slots.ErrClock` (availability always answers `HH:MM`); a
  duration below one minute has no grid, so no slot, where Ruby's
  `step(.., 0)` raises (availability refuses it before it is stored).
- `Interval` is this node's own type: slots may use availability only
  (go/internal C1), so booking turns calendar's `Busy` intervals and its
  padded bookings into `slots.Interval`. Their zone does not matter; they
  are compared as instants.
- DST (root V4): Go's `time.Date` picks an unspecified side for a time a
  zone repeats and shifts one it skips, so `Compute` never uses it on
  owner wall-clock. Each candidate's UTC offset is probed 26 hours before,
  at and 26 hours after the wall-clock time read as UTC; an offset is kept
  only when the instant it gives has that offset itself. No offset kept →
  skipped (spring-forward); two → the larger, the first occurrence
  (fall-back). This is TZInfo's `periods_for_local` in the Rails build.
