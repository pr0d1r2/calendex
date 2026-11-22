-- +goose Up
-- Event types of the availability node (availability §I, availability:V1):
-- what the owner offers, how long, with which buffers, notice and horizon.
-- Names, types, defaults, checks and comments as the Rails table (root V12,
-- rails availability README).
CREATE TABLE event_types (
  id bigserial PRIMARY KEY,
  slug character varying NOT NULL,
  name character varying NOT NULL,
  duration_min integer NOT NULL,
  buffer_before_min integer DEFAULT 0 NOT NULL,
  buffer_after_min integer DEFAULT 0 NOT NULL,
  min_notice_min integer DEFAULT 0 NOT NULL,
  horizon_days integer DEFAULT 60 NOT NULL,
  questions jsonb DEFAULT '[]'::jsonb NOT NULL,
  active boolean DEFAULT true NOT NULL,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL,
  CONSTRAINT event_types_slug_format CHECK (slug ~ '^[a-z0-9-]+$'),
  CONSTRAINT event_types_duration_range CHECK (duration_min BETWEEN 5 AND 480),
  CONSTRAINT event_types_minutes_not_negative CHECK (
    buffer_before_min >= 0 AND buffer_after_min >= 0 AND min_notice_min >= 0
  ),
  CONSTRAINT event_types_horizon_positive CHECK (horizon_days >= 1)
);

CREATE UNIQUE INDEX index_event_types_on_slug ON event_types (slug);

COMMENT ON TABLE event_types IS 'What the owner offers to book (availability §I)';
COMMENT ON COLUMN event_types.slug IS 'Booker path /:slug, [a-z0-9-]+, unique';
COMMENT ON COLUMN event_types.name IS 'Title shown to the booker';
COMMENT ON COLUMN event_types.duration_min IS 'Meeting length in minutes, 5..480';
COMMENT ON COLUMN event_types.buffer_before_min IS 'Free minutes kept before';
COMMENT ON COLUMN event_types.buffer_after_min IS 'Free minutes kept after';
COMMENT ON COLUMN event_types.min_notice_min IS 'Earliest start, minutes from now';
COMMENT ON COLUMN event_types.horizon_days IS 'Latest start, days from today';
COMMENT ON COLUMN event_types.questions IS 'Booker questions: [{key, label, required}]';
COMMENT ON COLUMN event_types.active IS 'Listed on / and bookable';

-- +goose Down
DROP TABLE event_types;
