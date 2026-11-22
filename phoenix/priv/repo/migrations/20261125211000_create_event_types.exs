defmodule Calendex.Repo.Migrations.CreateEventTypes do
  @moduledoc """
  Event types of the availability node (availability §I, availability:V1):
  what the owner offers, how long, with which buffers, notice and horizon.
  Names, comments, defaults, checks and the index follow the Rails table
  (root V12).
  """
  use Ecto.Migration

  # Every check below lands on the table created empty in this migration,
  # in the same transaction, so no row is scanned and no writer waits.
  # excellent_migrations:safety-assured-for-this-file check_constraint_added

  def change do
    create table(:event_types, comment: "What the owner offers to book (availability §I)") do
      add :slug, :varchar, null: false, comment: "Booker path /:slug, [a-z0-9-]+, unique"
      add :name, :varchar, null: false, comment: "Title shown to the booker"
      add :duration_min, :integer, null: false, comment: "Meeting length in minutes, 5..480"

      add :buffer_before_min, :integer,
        null: false,
        default: 0,
        comment: "Free minutes kept before"

      add :buffer_after_min, :integer, null: false, default: 0, comment: "Free minutes kept after"

      add :min_notice_min, :integer,
        null: false,
        default: 0,
        comment: "Earliest start, minutes from now"

      add :horizon_days, :integer,
        null: false,
        default: 60,
        comment: "Latest start, days from today"

      add :questions, :jsonb,
        null: false,
        default: fragment("'[]'::jsonb"),
        comment: "Booker questions: [{key, label, required}]"

      add :active, :boolean, null: false, default: true, comment: "Listed on / and bookable"

      timestamps(inserted_at: :created_at, precision: 6)
    end

    # The table is created empty a line above, in the same transaction, so
    # no live writer waits on this index.
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create unique_index(:event_types, [:slug], name: :index_event_types_on_slug)

    create constraint(:event_types, :event_types_slug_format, check: "slug ~ '^[a-z0-9-]+$'")

    create constraint(:event_types, :event_types_duration_range,
             check: "duration_min BETWEEN 5 AND 480"
           )

    create constraint(:event_types, :event_types_minutes_not_negative,
             check: "buffer_before_min >= 0 AND buffer_after_min >= 0 AND min_notice_min >= 0"
           )

    create constraint(:event_types, :event_types_horizon_positive, check: "horizon_days >= 1")
  end
end
