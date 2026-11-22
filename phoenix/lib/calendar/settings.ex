defmodule Calendex.Calendar.Settings do
  @moduledoc """
  The calendar node's settings: the `GOOGLE_*` env and `PORT` of root §I,
  read once at boot by config/runtime.exs (`config :calendex,
  Calendex.Calendar`), and the 2 s timeout every HTTP request gets
  (calendar:V3, .:V5).

  `override/1` replaces some of them for the calling process only: a test
  points the client at its own Bypass server and shortens the timeout,
  so tests stay `async: true` (phoenix C6). Controller tests run the
  endpoint in the test process, so the override reaches them too.
  """
  @timeout 2_000
  @override {__MODULE__, :override}

  @enforce_keys [:api_base, :oauth_base, :client_id, :client_secret, :redirect_uri]
  defstruct [:api_base, :oauth_base, :client_id, :client_secret, :redirect_uri, timeout: @timeout]

  @type t :: %__MODULE__{
          api_base: String.t(),
          oauth_base: String.t(),
          client_id: String.t(),
          client_secret: String.t(),
          redirect_uri: String.t(),
          timeout: pos_integer()
        }

  @doc "The settings in force for this process."
  @spec get() :: t()
  def get do
    overrides = Process.get(@override, [])

    :calendex
    |> Application.fetch_env!(Calendex.Calendar)
    |> Keyword.merge(overrides)
    |> then(&struct!(__MODULE__, &1))
  end

  @doc "Replaces these settings for the calling process only."
  @spec override(keyword()) :: :ok
  def override(settings) do
    Process.put(@override, settings)
    :ok
  end
end
