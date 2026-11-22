defmodule Calendex.Repo.Migrations.CreateDateOverrides do
  @moduledoc """
  Date overrides of the availability node (availability §I,
  availability:V1, availability:V2): on one local date, add hours to the
  weekly ones or remove hours from them, wall-clock in CALENDEX_TIME_ZONE.
  Names follow the Rails table (root V12).
  """
  use Ecto.Migration

  # Every check below lands on the table created empty in this migration,
  # in the same transaction, so no row is scanned and no writer waits.
  # excellent_migrations:safety-assured-for-this-file check_constraint_added

  def change do
    create table(:date_overrides, comment: "Hours added or removed on one date (.:V3, .:V4)") do
      add :date, :date, null: false, comment: "Local date in CALENDEX_TIME_ZONE"
      add :start_time, :time_usec, null: false, comment: "Local wall-clock start, inclusive"
      add :end_time, :time_usec, null: false, comment: "Local wall-clock end, exclusive"
      add :kind, :varchar, null: false, comment: "add | remove"

      timestamps(inserted_at: :created_at, precision: 6)
    end

    # The table is created empty a line above, in the same transaction, so
    # no live writer waits on this index.
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create index(:date_overrides, [:date, :start_time],
             name: :index_date_overrides_on_date_and_start_time
           )

    create constraint(:date_overrides, :date_overrides_kind,
             check: "kind = 'add' OR kind = 'remove'"
           )

    create constraint(:date_overrides, :date_overrides_start_before_end,
             check: "start_time < end_time"
           )
  end
end
