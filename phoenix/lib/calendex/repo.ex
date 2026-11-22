defmodule Calendex.Repo do
  @moduledoc "The one PostgreSQL database of this build (root C1, C2)."
  use Ecto.Repo,
    otp_app: :calendex,
    adapter: Ecto.Adapters.Postgres
end
