defmodule Calendex.Repo.Migrations.CreateAvailabilityRules do
  @moduledoc """
  Weekly availability of the availability node (availability §I,
  availability:V1, availability:V2): wall-clock ranges in
  CALENDEX_TIME_ZONE, never converted to UTC (.:V4). Weekday 0 Sunday ..
  6 Saturday, as Rails and PostgreSQL count. Names follow the Rails table
  (root V12).
  """
  use Ecto.Migration

  # Every check below lands on the table created empty in this migration,
  # in the same transaction, so no row is scanned and no writer waits.
  # excellent_migrations:safety-assured-for-this-file check_constraint_added

  def change do
    create table(:availability_rules,
             comment: "Weekly hours, wall-clock in CALENDEX_TIME_ZONE (.:V4)"
           ) do
      add :weekday, :integer, null: false, comment: "0 Sunday .. 6 Saturday"
      add :start_time, :time_usec, null: false, comment: "Local wall-clock start, inclusive"
      add :end_time, :time_usec, null: false, comment: "Local wall-clock end, exclusive"

      timestamps(inserted_at: :created_at, precision: 6)
    end

    # The table is created empty a line above, in the same transaction, so
    # no live writer waits on this index.
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create index(:availability_rules, [:weekday, :start_time],
             name: :index_availability_rules_on_weekday_and_start_time
           )

    create constraint(:availability_rules, :availability_rules_weekday_range,
             check: "weekday BETWEEN 0 AND 6"
           )

    create constraint(:availability_rules, :availability_rules_start_before_end,
             check: "start_time < end_time"
           )
  end
end
