defmodule Calendex.Calendar.Api do
  @moduledoc """
  The calendar API of the connected owner (calendar §I fn): free/busy and
  event insert | update | delete on the primary calendar, uncached (.:V5,
  root C4). Without a connected calendar there is nothing to ask: busy is
  empty and the event calls do nothing, asking Google nothing (calendar
  C1). `Calendex.Calendar` delegates here.
  """
  alias Calendex.Calendar.Call
  alias Calendex.Calendar.Credential
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Event
  alias Calendex.Calendar.Invite
  alias Calendex.Calendar.Resource

  @events "/calendars/primary/events"

  @typedoc "A busy interval: UTC start and end DateTimes, end exclusive."
  @type interval :: Resource.interval()

  @typedoc "What `busy/2` answers."
  @type busy_answer :: {:ok, [interval()]} | {:error, Error.t()}

  @typedoc "What `insert_event/1` and `update_event/2` answer: nil without a connected calendar."
  @type event_answer :: {:ok, Event.t() | nil} | {:error, Error.t()}

  @typedoc "What `delete_event/1` answers."
  @type delete_answer :: :ok | {:error, Error.t()}

  @typedoc "A moment, as a DateTime (UTC or zoned)."
  @type time :: DateTime.t()

  @typedoc "Google's id of an event."
  @type event_id :: String.t()

  @typedoc "The booking an event is for."
  @type invite :: Invite.t()

  @doc "Whether the owner connected a Google calendar."
  @spec connected?() :: boolean()
  def connected?, do: Credential.exists?()

  @doc "Busy intervals in `[from, to)`, as UTC intervals (.:V3, .:V5)."
  @spec busy(time(), time()) :: busy_answer()
  def busy(from, to) do
    query = Resource.free_busy(from, to)

    case call(:post, "/freeBusy", query) do
      :disconnected -> {:ok, []}
      {:ok, json} -> Resource.busy(json)
      {:error, error} -> {:error, error}
    end
  end

  @doc "Inserts the invite's event with a Meet link (.:V6)."
  @spec insert_event(invite()) :: event_answer()
  def insert_event(%Invite{} = invite) do
    body = Resource.with_meet(invite)
    event(:post, @events <> "?conferenceDataVersion=1", body)
  end

  @doc "Moves or renames the event to match the invite (.:V7)."
  @spec update_event(event_id(), invite()) :: event_answer()
  def update_event(id, %Invite{} = invite) do
    body = Resource.event(invite)
    event(:patch, path(id), body)
  end

  @doc """
  Deletes the event (.:V7). One already gone, 404 or 410, is deleted:
  a retry, or an event the owner removed, is done (.:V6).
  """
  @spec delete_event(event_id()) :: delete_answer()
  def delete_event(id) do
    case call(:delete, path(id), nil) do
      {:error, %Error{reason: {:status, gone}}} when gone in [404, 410] -> :ok
      {:error, error} -> {:error, error}
      _done -> :ok
    end
  end

  # A reply naming no event is an error too (.:V6).
  defp event(verb, path, body) do
    case call(verb, path, body) do
      :disconnected -> {:ok, nil}
      {:ok, json} -> Event.from(json)
      {:error, error} -> {:error, error}
    end
  end

  # The call as the connected owner; `:disconnected` without one.
  defp call(verb, path, body) do
    case Credential.current() do
      nil -> :disconnected
      credential -> Call.request(credential, verb, path, body)
    end
  end

  # An event's path, its id URL-escaped.
  defp path(id), do: @events <> "/" <> URI.encode(id, &URI.char_unreserved?/1)
end
