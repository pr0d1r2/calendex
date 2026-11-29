-- The analytics copy of bookings (analytics C3): the product columns and
-- types of root V12 (go/db/schema.sql), without bookings_no_overlap and
-- the advisory-lock path. Synthetic rows overlap freely: one owner cannot
-- hold millions of non-overlapping meetings. No index: every query scans.
DROP TABLE IF EXISTS bookings;

CREATE TABLE bookings (
    id bigint NOT NULL PRIMARY KEY,
    event_type_id bigint NOT NULL,
    start_at timestamp(6) without time zone NOT NULL,
    end_at timestamp(6) without time zone NOT NULL,
    buffer_before interval DEFAULT '00:00:00'::interval NOT NULL,
    buffer_after interval DEFAULT '00:00:00'::interval NOT NULL,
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
    CONSTRAINT bookings_sequence_not_negative CHECK ((sequence >= 0)),
    CONSTRAINT bookings_start_before_end CHECK ((start_at < end_at))
);
