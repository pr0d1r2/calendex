defmodule Calendex.Auth do
  @moduledoc """
  The auth node: magic-link sign-in, owner session, CSRF, the admin guard.
  Its boundary deps are the hub graph's (phoenix/lib C1) plus the core and
  web shells, which name no node (phoenix C2).

  Admin controllers `plug Calendex.Auth.RequireOwner`; admin LiveViews
  `on_mount Calendex.Auth.RequireOwner`; every admin page renders
  `<Calendex.Auth.Components.logout_form />`. Any page may ask
  `owner?/1` of its session.
  """
  use Boundary,
    top_level?: true,
    deps: [Calendex.Mail, Calendex, CalendexWeb],
    exports: [Components, RequireOwner, SessionController]

  @session_key "owner"

  # The owner session lives 14 days from sign-in (.:V11).
  @max_age 14 * 24 * 60 * 60

  @doc ~s(The one session key auth sets: `"owner" => ` the sign-in time, Unix seconds.)
  @spec session_key() :: String.t()
  def session_key, do: @session_key

  @doc "How long an owner session lasts after sign-in: 14 days, in seconds (.:V11)."
  @spec max_age() :: 1_209_600
  def max_age, do: @max_age

  @doc "The owner's session of a sign-in at `now`."
  @spec session(DateTime.t()) :: %{String.t() => integer()}
  def session(now \\ DateTime.utc_now()), do: %{@session_key => DateTime.to_unix(now)}

  @doc """
  Whether this session map is the owner's at `now` (.:V11): signed in
  less than 14 days ago. Anything else under the key, the bare `true`
  sessions held before wave 28 among it, is no owner.
  """
  @spec owner?(map(), DateTime.t()) :: boolean()
  def owner?(session, now \\ DateTime.utc_now()) do
    case Map.get(session, @session_key) do
      at when is_integer(at) -> (DateTime.to_unix(now) - at) in 0..(@max_age - 1)
      _other -> false
    end
  end
end
