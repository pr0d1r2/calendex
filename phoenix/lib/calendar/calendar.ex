defmodule Calendex.Calendar do
  @moduledoc """
  The calendar node: OAuth connect, encrypted credentials, the fake Google
  client. Its boundary deps are the hub graph's (phoenix/lib C1) plus the
  core and web shells, which name no node (phoenix C2).

  The public API (calendar §I fn): the owner's Google calendar as the
  other nodes see it. Every call goes to Google, uncached (.:V5, root C4).
  Without a connected calendar there is nothing to ask: `busy/2` is
  `{:ok, []}` and the event calls answer `{:ok, nil}` or `:ok`, asking
  Google nothing. A Google failure is `{:error, %Calendex.Calendar.Error{}}`;
  callers build a `Calendex.Calendar.Invite` and get back a
  `Calendex.Calendar.Event`.
  """
  use Boundary,
    top_level?: true,
    deps: [Calendex.Auth, Calendex, CalendexWeb],
    exports: [ConnectionController, Error, Event, Invite]

  alias Calendex.Calendar.Api
  alias Calendex.Calendar.Http

  @doc "Starts the Google client's own httpc profile (calendar:V4); the application calls it once at boot."
  @spec start_client() :: :ok
  defdelegate start_client(), to: Http, as: :start_profile

  @doc "Whether the owner connected a Google calendar."
  @spec connected?() :: boolean()
  defdelegate connected?(), to: Api

  @doc """
  Busy intervals within `[from, to)`: a list of `{start, end}` UTC
  DateTimes, end exclusive (.:V3, .:V5).
  """
  @spec busy(Api.time(), Api.time()) :: Api.busy_answer()
  defdelegate busy(from, to), to: Api

  @doc "Inserts the invite's event with a Meet link (.:V6); `{:ok, nil}` without a connected calendar."
  @spec insert_event(Api.invite()) :: Api.event_answer()
  defdelegate insert_event(invite), to: Api

  @doc "Moves the event with that id to match the invite (.:V7); `{:ok, nil}` without a connected calendar."
  @spec update_event(Api.event_id(), Api.invite()) :: Api.event_answer()
  defdelegate update_event(id, invite), to: Api

  @doc "Deletes the event with that id (.:V7); `:ok` without a connected calendar."
  @spec delete_event(Api.event_id()) :: Api.delete_answer()
  defdelegate delete_event(id), to: Api
end
