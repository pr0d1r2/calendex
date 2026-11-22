# slots pack: choices the other builds copy

The node spec (`SPEC.md`) is the law; these are the readings the Rails build
chose where it was silent. Phoenix and Go copy them, and prove it by running
the shared cases in `fixtures/slots/*.json` unchanged (slots V3).

## Public API

- `Slots.compute(query)` → the free slot starts, UTC `Time`s, ascending.
- `Slots::Query(offering, schedule, busy, now, range, tz)`:
  - `offering`: an `Availability::Offering` (duration, buffers, min notice,
    horizon);
  - `schedule`: an `Availability::Schedule` (owner zone, weekly ranges, date
    overrides); it carries the §I `rules` and `overrides` together;
  - `busy`: UTC time ranges, end exclusive;
  - `now`: a time;
  - `range`: local dates in `tz`, both ends included (the slot page passes
    `week..week + 6`);
  - `tz`: the booker's zone name.
- No DB, no HTTP, no clock read: `now` is an input.

## Rules

- Open hours of an owner date: that weekday's weekly ranges plus that date's
  `add` overrides, overlapping or touching ones merged into one range.
- Grid: wall-clock in the owner's zone, from each merged range's start, one
  step per duration; a slot's wall-clock end must not pass the range end.
- `remove` overrides drop every candidate whose wall-clock
  `[start, start + duration)` overlaps them (touching ends do not); they do
  not move the grid. Remove beats add.
- DST (root V4): a candidate whose wall-clock start does not exist is
  skipped; one that occurs twice takes the first occurrence (the larger UTC
  offset). Fit and removes stay wall-clock, so on a spring-forward night a
  slot may end past its range end in real time (case "spring-forward: fit
  to range end is wall-clock").
- Min notice: `start >= now + min_notice_min`, equal kept; with no notice no
  slot starts before `now`.
- Horizon: the start's owner-zone date `<= today + horizon_days`, today being
  `now`'s date in the owner's zone.
- Busy: the slot padded by the event type's buffers,
  `[start - buffer_before, start + duration + buffer_after)`, must not overlap
  any busy range; touching is free. Buffers count only against busy, never
  against hours or removes.
- The caller builds `busy`: the fake Google's intervals as they come, and
  each active booking padded by its own buffers,
  `[start_at - buffer_before, end_at + buffer_after)`, the range of the root
  V2 exclusion constraint.
- A slot is kept when its start's date in `tz` is inside `range`.

## Shared cases

`fixtures/slots/basic.json` (root V3) and `dst.json` (root V4, Europe/Warsaw
spring-forward 2026-03-29 and fall-back 2026-10-25) each hold
`{"cases": [...]}`. Every case is complete, with no defaults:

- `name`; `time_zone` (owner zone); `event_type` with `duration_min`,
  `buffer_before_min`, `buffer_after_min`, `min_notice_min`, `horizon_days`;
- `weekly`: `{weekday (0 Sunday), start_time, end_time}` as `"HH:MM"`;
- `overrides`: `{date, start_time, end_time, kind: "add" | "remove"}`;
- `busy`: `{start, end}` ISO 8601 UTC; `now` ISO 8601 UTC;
- `range`: `{first, last}` dates; `tz`;
- `expected`: slot starts, ISO 8601 UTC with `Z`, ascending.
