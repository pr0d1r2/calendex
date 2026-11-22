-- +goose Up
-- Date overrides of the availability node (availability §I,
-- availability:V1, availability:V2): on one local date, add hours to the
-- weekly ones or remove hours from them, wall-clock in CALENDEX_TIME_ZONE.
-- As the Rails table (root V12, rails availability README).
CREATE TABLE date_overrides (
  id bigserial PRIMARY KEY,
  date date NOT NULL,
  start_time time without time zone NOT NULL,
  end_time time without time zone NOT NULL,
  kind character varying NOT NULL,
  created_at timestamp(6) without time zone NOT NULL,
  updated_at timestamp(6) without time zone NOT NULL,
  CONSTRAINT date_overrides_kind CHECK (kind = 'add' OR kind = 'remove'),
  CONSTRAINT date_overrides_start_before_end CHECK (start_time < end_time)
);

CREATE INDEX index_date_overrides_on_date_and_start_time ON date_overrides (date, start_time);

COMMENT ON TABLE date_overrides IS 'Hours added or removed on one date (.:V3, .:V4)';
COMMENT ON COLUMN date_overrides.date IS 'Local date in CALENDEX_TIME_ZONE';
COMMENT ON COLUMN date_overrides.start_time IS 'Local wall-clock start, inclusive';
COMMENT ON COLUMN date_overrides.end_time IS 'Local wall-clock end, exclusive';
COMMENT ON COLUMN date_overrides.kind IS 'add | remove';

-- +goose Down
DROP TABLE date_overrides;
