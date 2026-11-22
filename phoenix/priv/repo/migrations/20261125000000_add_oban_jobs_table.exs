defmodule Calendex.Repo.Migrations.AddObanJobsTable do
  @moduledoc "Oban's tables in the build's one database (phoenix C4, root C1)."
  use Ecto.Migration

  def up, do: Oban.Migration.up(version: 14)

  def down, do: Oban.Migration.down(version: 1)
end
