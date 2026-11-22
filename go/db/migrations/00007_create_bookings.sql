-- +goose Up
-- Bookings of the booking node (booking §I). The exclusion constraint is
-- the race guard of root V2: two active bookings whose padded ranges
-- overlap cannot both commit, whatever the application checked before.
-- PostgreSQL indexes only immutable expressions and `timestamptz -
-- interval` is not, so times are UTC `timestamp` columns and the range is
-- `tsrange` (rails booking B1). Names, types, defaults, checks and
-- comments as the Rails table (root V12, rails booking README); no
-- foreign key to event_types, as there.
CREATE TABLE bookings (
  id bigserial PRIMARY KEY,
  event_type_id bigint NOT NULL,
  start_at timestamp(6) without time zone NOT NULL,
  end_at timestamp(6) without time zone NOT NULL,
  buffer_before interval DEFAULT 'PT0S' NOT NULL,
  buffer_after interval DEFAULT 'PT0S' NOT NULL,
  name character varying NOT NULL,
  email character varying NOT NULL,
  answers jsonb DEFAULT '{}'::jsonb NOT NULL,
  tz character varying NOT NULL,
  token_sha256 character varying NOT NULL,
  google_event_id character varying,
  meet_url character varying,
  cancelled_at timestamp(6) without time zone,
  sequence integer DEFAULT 0 NOT NULL,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL,
  CONSTRAINT bookings_start_before_end CHECK (start_at < end_at),
  CONSTRAINT bookings_sequence_not_negative CHECK (sequence >= 0),
  CONSTRAINT bookings_no_overlap EXCLUDE USING gist (
    tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&
  ) WHERE (cancelled_at IS NULL)
);

CREATE INDEX index_bookings_on_event_type_id ON bookings (event_type_id);
CREATE UNIQUE INDEX index_bookings_on_token_sha256 ON bookings (token_sha256);

COMMENT ON TABLE bookings IS 'Booked meetings of the booker pages (booking §I)';
COMMENT ON COLUMN bookings.event_type_id IS 'Event type booked; no foreign key, see booking README';
COMMENT ON COLUMN bookings.start_at IS 'Meeting start, UTC (.:V4)';
COMMENT ON COLUMN bookings.end_at IS 'Meeting end, UTC, exclusive';
COMMENT ON COLUMN bookings.buffer_before IS 'Event type buffer before, kept free';
COMMENT ON COLUMN bookings.buffer_after IS 'Event type buffer after, kept free';
COMMENT ON COLUMN bookings.name IS 'Booker name';
COMMENT ON COLUMN bookings.email IS 'Booker email';
COMMENT ON COLUMN bookings.answers IS 'Answers to the event type questions by key';
COMMENT ON COLUMN bookings.tz IS 'Booker zone, Area/City, for pages and mail (.:V4)';
COMMENT ON COLUMN bookings.token_sha256 IS 'Hex SHA-256 of the booker token (.:V9)';
COMMENT ON COLUMN bookings.google_event_id IS 'Google event id once inserted (.:V6)';
COMMENT ON COLUMN bookings.meet_url IS 'Meet link of the Google event (.:V6)';
COMMENT ON COLUMN bookings.cancelled_at IS 'When the booker cancelled; null while active';
COMMENT ON COLUMN bookings.sequence IS '.ics SEQUENCE, +1 per reschedule (.:V7)';

-- +goose Down
DROP TABLE bookings;
