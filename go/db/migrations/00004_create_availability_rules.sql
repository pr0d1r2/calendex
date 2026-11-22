-- +goose Up
-- Weekly availability of the availability node (availability §I,
-- availability:V1, availability:V2): wall-clock ranges in
-- CALENDEX_TIME_ZONE, never converted to UTC (.:V4). As the Rails table
-- (root V12, rails availability README).
CREATE TABLE availability_rules (
  id bigserial PRIMARY KEY,
  weekday integer NOT NULL,
  start_time time without time zone NOT NULL,
  end_time time without time zone NOT NULL,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL,
  CONSTRAINT availability_rules_weekday_range CHECK (weekday BETWEEN 0 AND 6),
  CONSTRAINT availability_rules_start_before_end CHECK (start_time < end_time)
);

CREATE INDEX index_availability_rules_on_weekday_and_start_time ON availability_rules (weekday, start_time);

COMMENT ON TABLE availability_rules IS 'Weekly hours, wall-clock in CALENDEX_TIME_ZONE (.:V4)';
COMMENT ON COLUMN availability_rules.weekday IS '0 Sunday .. 6 Saturday';
COMMENT ON COLUMN availability_rules.start_time IS 'Local wall-clock start, inclusive';
COMMENT ON COLUMN availability_rules.end_time IS 'Local wall-clock end, exclusive';

-- +goose Down
DROP TABLE availability_rules;
