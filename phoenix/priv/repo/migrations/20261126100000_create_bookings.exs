defmodule Calendex.Repo.Migrations.CreateBookings do
  @moduledoc """
  Bookings of the booking node (booking §I). The exclusion constraint is
  the race guard of root V2: two active bookings whose padded ranges
  overlap cannot both commit, whatever the application checked before.
  PostgreSQL indexes only immutable expressions and `timestamptz -
  interval` is not, so times are UTC `timestamp` columns and the range is
  `tsrange` (root B6, rails booking B1). Names, comments, defaults, checks
  and indexes follow the Rails table (root V12); no foreign key to
  `event_types` (booking README).
  """
  use Ecto.Migration

  # Every check and the exclusion constraint below land on the table created
  # empty in this migration, in the same transaction, so no row is scanned
  # and no writer waits.
  # excellent_migrations:safety-assured-for-this-file check_constraint_added
  # excellent_migrations:safety-assured-for-this-file raw_sql_executed

  def change do
    create table(:bookings, comment: "Booked meetings of the booker pages (booking §I)") do
      add :event_type_id, :bigint,
        null: false,
        comment: "Event type booked; no foreign key, see booking README"

      add :start_at, :utc_datetime_usec,
        precision: 6,
        null: false,
        comment: "Meeting start, UTC (.:V4)"

      add :end_at, :utc_datetime_usec,
        precision: 6,
        null: false,
        comment: "Meeting end, UTC, exclusive"

      add :buffer_before, :interval,
        null: false,
        default: fragment("'PT0S'::interval"),
        comment: "Event type buffer before, kept free"

      add :buffer_after, :interval,
        null: false,
        default: fragment("'PT0S'::interval"),
        comment: "Event type buffer after, kept free"

      add :name, :varchar, null: false, comment: "Booker name"
      add :email, :varchar, null: false, comment: "Booker email"

      add :answers, :jsonb,
        null: false,
        default: fragment("'{}'::jsonb"),
        comment: "Answers to the event type questions by key"

      add :tz, :varchar, null: false, comment: "Booker zone, Area/City, for pages and mail (.:V4)"
      add :token_sha256, :varchar, null: false, comment: "Hex SHA-256 of the booker token (.:V9)"
      add :google_event_id, :varchar, comment: "Google event id once inserted (.:V6)"
      add :meet_url, :varchar, comment: "Meet link of the Google event (.:V6)"

      add :cancelled_at, :utc_datetime_usec,
        precision: 6,
        comment: "When the booker cancelled; null while active"

      add :sequence, :integer,
        null: false,
        default: 0,
        comment: ".ics SEQUENCE, +1 per reschedule (.:V7)"

      timestamps(inserted_at: :created_at, precision: 6)
    end

    # The table is created empty a few lines above, in the same transaction,
    # so no live writer waits on these indexes.
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create index(:bookings, [:event_type_id], name: :index_bookings_on_event_type_id)

    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create unique_index(:bookings, [:token_sha256], name: :index_bookings_on_token_sha256)

    create constraint(:bookings, :bookings_start_before_end, check: "start_at < end_at")
    create constraint(:bookings, :bookings_sequence_not_negative, check: "sequence >= 0")

    # Root V2: Ecto has no exclusion-constraint DDL, so the Rails SQL as is.
    execute(
      """
      ALTER TABLE bookings ADD CONSTRAINT bookings_no_overlap
      EXCLUDE USING gist (tsrange(start_at - buffer_before, end_at + buffer_after) WITH &&)
      WHERE (cancelled_at IS NULL)
      """,
      "ALTER TABLE bookings DROP CONSTRAINT bookings_no_overlap"
    )
  end
end
