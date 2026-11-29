-- name: InsertBooking :one
-- Books a slot (root §I POST /:slug/bookings): buffers copied from the
-- event type in minutes; the exclusion constraint bookings_no_overlap
-- refuses an overlapping active booking with 23P01 (.:V2, booking:V1).
INSERT INTO bookings (
event_type_id, start_at, end_at, buffer_before, buffer_after,
name, email, answers, tz, token_sha256, created_at, updated_at
) VALUES (
@event_type_id, @start_at, @end_at,
make_interval(mins => sqlc.arg(buffer_before_min)::integer),
make_interval(mins => sqlc.arg(buffer_after_min)::integer),
@name, @email, @answers, @tz, @token_sha256, @now, @now
)
RETURNING id;

-- name: LockBookingDay :exec
-- Takes the transaction's advisory lock of one UTC date ('YYYY-MM-DD')
-- a write's padded range touches, the same SQL in every build (root V2,
-- root B8, booking B3): an insert or a move runs it first, once per
-- date, ascending.
SELECT pg_advisory_xact_lock(hashtext('calendex:booking:' || sqlc.arg(day)::text));

-- name: BookingByToken :one
-- The booking of a token's SHA-256 (.:V9), with its padded range.
SELECT
id, event_type_id, start_at, end_at, name, email, answers, tz,
coalesce(google_event_id, '')::text AS google_event_id,
coalesce(meet_url, '')::text AS meet_url,
cancelled_at, sequence, created_at,
(start_at - buffer_before)::timestamp AS padded_start,
(end_at + buffer_after)::timestamp AS padded_end
FROM bookings
WHERE token_sha256 = @token_sha256;

-- name: BookingByID :one
-- The booking with that id, as BookingByToken.
SELECT
id, event_type_id, start_at, end_at, name, email, answers, tz,
coalesce(google_event_id, '')::text AS google_event_id,
coalesce(meet_url, '')::text AS meet_url,
cancelled_at, sequence, created_at,
(start_at - buffer_before)::timestamp AS padded_start,
(end_at + buffer_after)::timestamp AS padded_end
FROM bookings
WHERE id = @id;

-- name: PaddedBookings :many
-- The padded ranges of the active bookings touching [since, until), but
-- the one skipped (0: none): what slots must keep free (.:V2, .:V3).
SELECT
(start_at - buffer_before)::timestamp AS padded_start,
(end_at + buffer_after)::timestamp AS padded_end
FROM bookings
WHERE cancelled_at IS NULL
AND start_at < @until
AND end_at > @since
AND id <> @skip_id;

-- name: CancelBooking :execrows
-- Cancels it once: a second or concurrent cancel matches no row.
UPDATE bookings
SET cancelled_at = sqlc.arg(now)::timestamp, updated_at = sqlc.arg(now)::timestamp
WHERE id = @id AND cancelled_at IS NULL;

-- name: MoveBooking :one
-- Moves an active booking to start_at, same length and buffers, and
-- answers its new SEQUENCE: + 1 on the row the UPDATE locked, so a move
-- racing another waits for it and counts from its SEQUENCE (.:V7); no
-- row when cancelled; 23P01 when the new range is taken (booking:V1).
UPDATE bookings
SET start_at = sqlc.arg(start_at)::timestamp,
end_at = sqlc.arg(start_at)::timestamp + (end_at - start_at),
sequence = sequence + 1,
updated_at = @now
WHERE id = @id AND cancelled_at IS NULL
RETURNING sequence;

-- name: SetEvent :one
-- Keeps the inserted Google event's id and Meet link (.:V6) and answers
-- whether the booking was cancelled meanwhile: its event is then deleted.
UPDATE bookings
SET google_event_id = sqlc.arg(google_event_id)::text,
meet_url = nullif(sqlc.arg(meet_url)::text, ''),
updated_at = @now
WHERE id = @id
RETURNING (cancelled_at IS NOT NULL)::boolean AS cancelled;

-- name: ClearEvent :exec
-- Forgets a deleted event's id: an id is kept only while its booking is
-- active (.:V6). The Meet link stays for the cancel mail.
UPDATE bookings
SET google_event_id = NULL, updated_at = @now
WHERE id = @id;

-- name: TurnTaken :one
-- Whether a notice or mail job of the booking with an earlier turn is
-- still to finish: notice jobs of one booking run one at a time, in
-- order (.:V6). A job's turn is the notice that queued it (args origin),
-- else its own id.
SELECT EXISTS (
SELECT 1 FROM river_job
WHERE kind = ANY(sqlc.arg(kinds)::text[])
AND args @> jsonb_build_object('id', sqlc.arg(booking_id)::bigint)
AND coalesce((args->>'origin')::bigint, id) < sqlc.arg(turn)::bigint
AND state NOT IN ('completed', 'cancelled', 'discarded')
)::boolean AS taken;

-- name: AdminBookings :many
-- The admin list (booking:T4): bookings ending at since or later, by
-- start, at most 500 (rails booking README).
SELECT id, event_type_id, start_at, end_at, name, email, cancelled_at
FROM bookings
WHERE end_at >= @since
ORDER BY start_at, id
LIMIT 500;

-- name: UpcomingBookings :many
-- Active bookings starting in [since, until), by start (booking §I
-- upcoming, for reminder).
SELECT id, event_type_id, start_at, end_at, name, email, tz, created_at, cancelled_at, sequence
FROM bookings
WHERE cancelled_at IS NULL
AND start_at >= @since
AND start_at < @until
ORDER BY start_at, id;

-- name: SummaryByID :one
-- The summary of the booking with that id (booking §I find).
SELECT id, event_type_id, start_at, end_at, name, email, tz, created_at, cancelled_at, sequence
FROM bookings
WHERE id = @id;
