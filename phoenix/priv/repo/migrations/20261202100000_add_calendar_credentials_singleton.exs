defmodule Calendex.Repo.Migrations.AddCalendarCredentialsSingleton do
  @moduledoc """
  At most one `calendar_credentials` row (calendar §I, .:V10): a unique
  index on the constant `true`, so a second row is refused and `store`
  upserts onto the first. Two stores in flight each deleted nothing the
  other had committed and both inserted (phoenix/lib/calendar B4). No
  column is added (root V12); the table holds at most one row, so the
  index builds at once and no live writer waits on it.
  """
  use Ecto.Migration

  def change do
    # excellent_migrations:safety-assured-for-next-line index_not_concurrently
    create unique_index(:calendar_credentials, ["(true)"],
             name: :index_calendar_credentials_singleton
           )
  end
end
