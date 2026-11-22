-- Wall-clock ranges (availability:V2, .:V4): times go in and come out as
-- "HH:MM" text, cast by PostgreSQL, so no Go zone ever touches them.

-- name: ListRules :many
-- Every weekly range, by weekday then start (rails availability README).
SELECT
id, weekday,
to_char(start_time, 'HH24:MI')::text AS start_time,
to_char(end_time, 'HH24:MI')::text AS end_time
FROM availability_rules
ORDER BY weekday, start_time;

-- name: CreateRule :one
-- A weekly range, unless it overlaps another on its weekday; touching
-- ends do not overlap. No row when it does (rails availability README).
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

-- name: DeleteRule :execrows
-- Removes one weekly range; no row when it is gone.
DELETE FROM availability_rules WHERE id = @id;

-- name: ListOverrides :many
-- Every date override, by date then start.
SELECT
id, date,
to_char(start_time, 'HH24:MI')::text AS start_time,
to_char(end_time, 'HH24:MI')::text AS end_time,
kind
FROM date_overrides
ORDER BY date, start_time;

-- name: ListOverridesBetween :many
-- The overrides from one local date to another, both included, as
-- rules(event_type) hands them to slots.
SELECT
id, date,
to_char(start_time, 'HH24:MI')::text AS start_time,
to_char(end_time, 'HH24:MI')::text AS end_time,
kind
FROM date_overrides
WHERE date BETWEEN sqlc.arg(first)::date AND sqlc.arg(last)::date
ORDER BY date, start_time;

-- name: CreateOverride :one
-- A date override, unless it overlaps another of its kind on its date;
-- an add and a remove may overlap (remove wins, .:V3). No row when it does.
INSERT INTO date_overrides (date, start_time, end_time, kind, created_at, updated_at)
SELECT
sqlc.arg(date)::date, sqlc.arg(start_time)::text::time, sqlc.arg(end_time)::text::time,
sqlc.arg(kind)::text, now() AT TIME ZONE 'UTC', now() AT TIME ZONE 'UTC'
WHERE NOT EXISTS (
SELECT 1 FROM date_overrides AS sibling
WHERE sibling.date = sqlc.arg(date)::date
AND sibling.kind = sqlc.arg(kind)::text
AND sibling.start_time < sqlc.arg(end_time)::text::time
AND sibling.end_time > sqlc.arg(start_time)::text::time
)
RETURNING id;

-- name: DeleteOverride :execrows
-- Removes one date override; no row when it is gone.
DELETE FROM date_overrides WHERE id = @id;
