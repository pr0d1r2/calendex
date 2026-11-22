defmodule Calendex.Availability.Settings do
  @moduledoc """
  The node's one setting from root §I env, `CALENDEX_TIME_ZONE`, read once
  at boot by config/runtime.exs (default `Europe/Warsaw`, the contract
  suite's), which stops the boot on an unknown zone. No code reads the
  environment at run time.
  """

  @doc "See `Calendex.Availability.time_zone/0`."
  @spec time_zone() :: String.t()
  def time_zone do
    :calendex
    |> Application.fetch_env!(Calendex.Availability)
    |> Keyword.fetch!(:time_zone)
  end
end
