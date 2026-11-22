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

  @doc ~s(The one session key auth sets: `"owner" => true` once the owner redeemed a link.)
  @spec session_key() :: String.t()
  def session_key, do: @session_key

  @doc "Whether this session map is the owner's (.:V11)."
  @spec owner?(map()) :: boolean()
  def owner?(session), do: Map.get(session, @session_key) == true
end
