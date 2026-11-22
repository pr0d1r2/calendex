-- name: ListEventTypes :many
-- Every event type, active or not, as /admin/event_types lists them.
SELECT * FROM event_types ORDER BY name, id;

-- name: ListActiveEventTypes :many
-- The active ones by name, as / lists them (rails availability README).
SELECT * FROM event_types WHERE active ORDER BY name, id;

-- name: ActiveEventTypeBySlug :one
-- The active event type at /:slug.
SELECT * FROM event_types WHERE active AND slug = @slug;

-- name: EventTypeByID :one
-- Any event type, inactive too: a booking outlives its event type's
-- switch-off (rails availability README).
SELECT * FROM event_types WHERE id = @id;

-- name: CreateEventType :one
-- A new event type; no row when its slug is taken (availability:V1).
-- ON CONFLICT, not the index's error, so a refusal leaves a transaction
-- usable.
INSERT INTO event_types (
slug, name, duration_min, buffer_before_min, buffer_after_min,
min_notice_min, horizon_days, questions, active, created_at, updated_at
) VALUES (
@slug, @name, @duration_min, @buffer_before_min, @buffer_after_min,
@min_notice_min, @horizon_days, @questions, @active,
now() AT TIME ZONE 'UTC', now() AT TIME ZONE 'UTC'
)
ON CONFLICT (slug) DO NOTHING
RETURNING id;

-- name: UpdateEventType :execrows
-- Every field of one event type; no row when another one holds its new
-- slug (availability:V1) or it is gone.
UPDATE event_types SET
slug = @slug, name = @name, duration_min = @duration_min,
buffer_before_min = @buffer_before_min, buffer_after_min = @buffer_after_min,
min_notice_min = @min_notice_min, horizon_days = @horizon_days,
questions = @questions, active = @active,
updated_at = now() AT TIME ZONE 'UTC'
WHERE event_types.id = sqlc.arg(id)::bigint AND NOT EXISTS (
SELECT 1 FROM event_types AS other WHERE other.slug = @slug AND other.id <> sqlc.arg(id)::bigint
);

-- name: DeleteEventType :execrows
-- Removes one event type; no row when it is gone.
DELETE FROM event_types WHERE id = @id;
