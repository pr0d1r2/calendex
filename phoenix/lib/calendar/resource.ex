defmodule Calendex.Calendar.Resource do
  @moduledoc """
  The Google Calendar JSON the API client sends and reads: the freeBusy
  query and answer, and the events resource of an invite.
  """
  alias Calendex.Calendar.Error
  alias Calendex.Calendar.Invite

  @typedoc "A busy interval: UTC start and end, end exclusive."
  @type interval :: {DateTime.t(), DateTime.t()}

  @typedoc "A freeBusy query body."
  @type query :: %{timeMin: String.t(), timeMax: String.t(), items: [%{id: String.t()}, ...]}

  @typedoc "The events-resource fields an invite sets."
  @type event :: %{
          summary: String.t(),
          start: %{dateTime: String.t()},
          end: %{dateTime: String.t()},
          attendees: [%{email: String.t()}, ...]
        }

  @typedoc "An insert body: the event plus its Meet request."
  @type event_with_meet :: %{
          summary: String.t(),
          start: %{dateTime: String.t()},
          end: %{dateTime: String.t()},
          attendees: [%{email: String.t()}, ...],
          conferenceData: %{
            createRequest: %{requestId: String.t(), conferenceSolutionKey: %{type: String.t()}}
          }
        }

  @doc "The freeBusy query for a time range, primary calendar only, times in UTC."
  @spec free_busy(DateTime.t(), DateTime.t()) :: query()
  def free_busy(from, to) do
    %{timeMin: utc(from), timeMax: utc(to), items: [%{id: "primary"}]}
  end

  @doc "The primary calendar's busy list of a freeBusy answer as UTC intervals; absent means none."
  @spec busy(term()) :: {:ok, [interval()]} | {:error, Error.t()}
  def busy(%{"calendars" => %{"primary" => %{"busy" => busy}}}) when is_list(busy) do
    busy
    |> Enum.map(&interval/1)
    |> Enum.reduce_while({:ok, []}, &collect/2)
    |> reversed()
  end

  def busy(%{}), do: {:ok, []}
  def busy(_json), do: {:error, %Error{message: "Google answered no free/busy"}}

  @doc "The events-resource fields an invite sets (update sends these)."
  @spec event(Invite.t()) :: event()
  def event(%Invite{} = invite) do
    %{
      summary: invite.summary,
      start: %{dateTime: utc(invite.start_at)},
      end: %{dateTime: utc(invite.end_at)},
      attendees: [%{email: invite.email}]
    }
  end

  @doc """
  The insert body: the event plus a Meet request keyed by the booking id,
  so a retried insert asks for the same conference (.:V6).
  """
  @spec with_meet(Invite.t()) :: event_with_meet()
  def with_meet(%Invite{id: id} = invite) do
    request = %{requestId: to_string(id), conferenceSolutionKey: %{type: "hangoutsMeet"}}

    invite
    |> event()
    |> Map.put(:conferenceData, %{createRequest: request})
  end

  # ISO 8601 in UTC to the second, as Rails' `utc.iso8601`.
  defp utc(at) do
    at
    |> DateTime.shift_zone!("Etc/UTC")
    |> DateTime.truncate(:second)
    |> DateTime.to_iso8601()
  end

  defp interval(%{"start" => start, "end" => finish})
       when is_binary(start) and is_binary(finish) do
    with {:ok, from, _offset} <- DateTime.from_iso8601(start),
         {:ok, to, _offset} <- DateTime.from_iso8601(finish) do
      {:ok, {from, to}}
    end
  end

  defp interval(_busy), do: {:error, :interval}

  defp collect({:ok, interval}, {:ok, intervals}), do: {:cont, {:ok, [interval | intervals]}}

  defp collect(_error, _acc),
    do: {:halt, {:error, %Error{message: "Google answered a bad busy interval"}}}

  defp reversed({:ok, intervals}), do: {:ok, Enum.reverse(intervals)}
  defp reversed(error), do: error
end
